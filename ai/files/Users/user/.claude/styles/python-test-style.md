# Python test style

Conventions for test bodies. Test docstrings and test class docstrings live in `python-docstring-style.md`.

## Test doubles

Build a real instance of the type for anything that flows *through* the code under test. Reserve `MagicMock` for the edges the test can't or shouldn't reach.

- **Real instance** for values the code under test reads, branches on, or passes along: Pydantic models, dataclasses, ORM rows, enums, plain domain objects.
- **`MagicMock`** for genuine boundaries only:
  - Network and SDK clients (HTTP sessions, cloud SDK resources).
  - The persistence call itself (`Model.get`, `Model.safe_get`, `Model.save`), so the test needs no database.
  - A collaborator whose call order or call arguments are the thing being asserted.

### Why the default is a real instance

A `MagicMock` skips the type's validation, so the test passes on a shape the real constructor would reject. It also answers every attribute with a fresh truthy mock, so a test can assert on a branch the real type makes unreachable. Either way the result is a green test describing behavior that cannot happen in production.

Avoid:

```python
subscription = MagicMock()
subscription.seats = 5
```

Nothing here fails when `Subscription` gains a required field the code under test reads, and `subscription.is_trialing` answers truthy even for a type that has no such attribute.

Prefer:

```python
subscription = Subscription(plan="pro", seats=5)
```

The constructor enforces the real shape, so a drifted model fails in the test rather than in production.

### The usual shape

Patch the persistence boundary, hand it a real instance:

```python
@patch.object(Subscription, "get")
def test_renew_extends_the_paid_through_date(
    self,
    mock_Subscription_get,
) -> None:
    """Ensure renew advances paid_through by one billing period."""
    mock_Subscription_get.return_value = Subscription(plan="pro", seats=5)
```

### When a mock is still right

Reach for `MagicMock` when the real object can't be built cheaply or when the assertion is about the interaction rather than the value:

- The type needs a live connection, a credential, or a container to construct.
- The test asserts call order across a collaborator (`mock.method_calls`), which a real instance doesn't record.
- The double stands in for a third-party client whose real constructor would perform I/O.

Prefer a narrow double over a blanket one: patch the single method at the boundary rather than replacing the whole class, so the rest of the type stays real.

### Let the real code raise

Drive a failure through the production code that raises it; never hand-write the exception as a mock's `side_effect`. Patch the boundary underneath (the query, the client call) to return the state that triggers the failure, then let the real function raise its own error.

- A scripted raise proves only that the caller handles an exception the test invented. The real check could stop raising, raise a different type or change its message while the test stays green.
- A repro test built on a scripted raise passes against the unfixed code just as well as the real one would, so it never shows the bug it claims to reproduce.

Avoid:

```python
@patch("billing.lookup_plan")
def test_renew_skips_unknown_plan(
    self,
    mock_lookup_plan,
) -> None:
    mock_lookup_plan.side_effect = ValueError("no plan named 'gold'")
```

Prefer:

```python
@patch.object(Plan, "query")
def test_renew_skips_unknown_plan(
    self,
    mock_Plan_query,
) -> None:
    mock_Plan_query.return_value = iter([])
```

Here `lookup_plan` runs for real against an empty result and raises the error production raises, so any assertion on its message checks the production text.

A scripted `side_effect` exception is still right at a genuine boundary, where no code of ours sits between the test and the raise: a network client timing out, an SDK call rejecting credentials.

## Patching

Patch with `@patch` / `@patch.object` decorators, not `with patch()` blocks. The decorators name every double in the signature, so the reader sees the whole set of patches before the first line of the body, and the body stays flat instead of gaining an indentation level per patch.

- Import `patch` directly (`from unittest.mock import patch`), never through the `mock.` prefix.
- Stack one decorator per patch. The bottom decorator binds the first mock parameter, so list the parameters in reverse decorator order.
- Name each parameter `mock_<target>` after what it replaces (`mock_requests_post`, `mock_Subscription_get`).

Avoid:

```python
def test_renew_posts_the_invoice(self) -> None:
    with (
        patch("billing.requests.post") as mock_post,
        patch.object(Subscription, "get") as mock_get,
    ):
        mock_get.return_value = Subscription(plan="pro", seats=5)
        renew("sub_1")
        mock_post.assert_called_once()
```

Prefer:

```python
@patch.object(Subscription, "get")
@patch("billing.requests.post")
def test_renew_posts_the_invoice(
    self,
    mock_requests_post,
    mock_Subscription_get,
) -> None:
    mock_Subscription_get.return_value = Subscription(plan="pro", seats=5)
    renew("sub_1")
    mock_requests_post.assert_called_once()
```

`with patch()` is still right in two places: a pytest fixture that yields inside the patch, and a test where the patch has to end partway through so the real behavior can be observed afterwards.

## Clock

Freeze the clock with `@freeze_time` whenever a fixture's time meets code reading the current time: an expiry, an age, a cutoff.

Avoid:

```python
def test_trial_is_active_before_it_ends(self) -> None:
    subscription = Subscription(plan="pro", trial_ends_at=datetime(2030, 1, 1))
    self.assertTrue(subscription.is_trialing)
```

Prefer:

```python
@freeze_time("2029-12-31 12:00:00")
def test_trial_is_active_before_it_ends(self) -> None:
    subscription = Subscription(plan="pro", trial_ends_at=datetime(2030, 1, 1))
    self.assertTrue(subscription.is_trialing)
```
