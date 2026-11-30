#



##



-
-
  -
  -
  -

###





```python


```





```python

```



###



```python







```

###



-
-
-



###



-
-



```python






```



```python






```





##



-
-
-



```python








```



```python










```



## Clock

A fixed date checked against the real clock passes until that date arrives, then fails on every branch at once, often weeks after the test merged and with no change anywhere to point at. A date relative to now (`datetime.now() + timedelta(hours=1)`) avoids the cliff too, but it can't assert an exact value, so freezing is the default.

Avoid:

```python



```

Prefer:

```python




```
