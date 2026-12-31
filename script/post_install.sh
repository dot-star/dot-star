# Install the named apt packages from freshly downloaded package lists.
# Skip each one this release doesn't publish, since a single unknown name makes apt install none of them.
install_apt_packages() {
    local package
    local installable_packages=()

    # Refresh first: a new machine ships with empty lists, which leave apt unable to find any package.
    if ! sudo apt-get "update"; then
        warn "Failed to refresh apt's package lists; some packages may not install." "sudo apt-get update"
    fi

    # Ask apt with a dry run, so the answer covers dependencies too.
    for package in "${@}"; do
        if apt-get \
            "install" \
            --simulate \
            --yes \
            "${package}" >/dev/null 2>&1; then
            installable_packages+=("${package}")
        else
            warn "Skipped \"${package}\": apt can't install it on this release." "apt-get install --simulate ${package}"
        fi
    done

    if [[ ${#installable_packages[@]} -gt 0 ]]; then
        sudo apt-get "install" --yes "${installable_packages[@]}"
    fi
}

bt_push "pre-OS git config"

# Configure global gitignore.
ensure_symlink "${DOT_STAR_ROOT}/tools/version_control/.gitignore" "${HOME}/.gitignore"
git config --global core.excludesfile "~/.gitignore"

# Enable color in git.
git config --global color.ui true

# Suppress the "(use ...)" hint lines in `git status` output.
git config --global advice.statusHints false

# https://git-scm.com/docs/git-config#Documentation/git-config.txt-colordiffltslotgt
# https://git-scm.com/docs/git-config#Documentation/git-config.txt-color
git config --global color.diff.func magenta

# Use muted color for the file names.
# https://git-scm.com/docs/git-config#Documentation/git-config.txt-colordiffltslotgt
# https://git-scm.com/docs/git-config#Documentation/git-config.txt-color
git config --global color.diff.meta blue

# Colorize the branch name in long-form `git status` ("On branch X").
# https://git-scm.com/docs/git-config#Documentation/git-config.txt-colorstatusltslotgt
git config --global color.status.branch "yellow bold"

# Set the upstream automatically on a new branch's first push, so a bare `git push` creates origin/<branch> instead of failing with "no upstream branch".
git config --global push.autoSetupRemote true

# Track a remote branch only when its name matches, so `git checkout -B <branch> origin/main` leaves <branch> with no upstream instead of pointing a bare `git push` at main.
git config --global branch.autoSetupMerge simple

# Block a commit made under a test identity in every repo; a config hook runs alongside each repo's own `pre-commit`.
git config --global hook.check-commit-identity-is-real.event "pre-commit"
git config --global hook.check-commit-identity-is-real.command "bash '${DOT_STAR_ROOT}/tools/version_control/check_commit_identity_is_real.sh'"

# Block a commit adding or renaming a file to a name that breaks the naming style in every repo, whatever made the file.
git config --global hook.check-new-file-names.event "pre-commit"
git config --global hook.check-new-file-names.command "python3 '${DOT_STAR_ROOT}/tools/version_control/check_new_file_names.py'"

# Record each worktree a Claude session adds in any repo, so new tabs open there and the status line names it.
git config --global hook.record-worktree-when-git-adds-one.event "post-checkout"
git config --global hook.record-worktree-when-git-adds-one.command "bash '${DOT_STAR_ROOT}/tools/version_control/record_worktree_when_git_adds_one.sh'"
bt_pop

if [[ "${OSTYPE}" == "darwin"* ]]; then
    bt_push "darwin section"

    # Install brew.
    if dot_star_brew_missing; then
        brew_installer="$(
            curl \
                --fail \
                --location \
                --show-error \
                --silent \
                --user-agent "" \
                "https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh"
        )"
        /bin/bash -c "${brew_installer}"

        # Put brew on PATH for the steps below; on Apple Silicon it installs outside the default PATH.
        apple_silicon_brew="/opt/homebrew/bin/brew"
        if [[ -x "${apple_silicon_brew}" ]]; then
            eval "$("${apple_silicon_brew}" shellenv "bash")"
        fi
    fi

    bt_push "xcode license"

    # Accept the Xcode license before brew installs anything. An unaccepted
    # license fails every formula that shells out to `xcodebuild` (macvim --HEAD,
    # in practice) with "You have not agreed to the Xcode license."
    if dot_star_xcode_license_pending; then
        if ! sudo xcodebuild -license accept; then
            warn "Xcode license is still unaccepted; formulae that build with xcodebuild will fail." "sudo xcodebuild -license accept"
        fi
    fi
    bt_pop

    # Skip upgrading bash: zsh replaced it as the default shell. The old steps,
    # which fixed "-bash: shopt: autocd: invalid shell option name":
    #brew install bash
    #sudo bash -c "echo /usr/local/bin/bash >> /etc/shells"
    #chsh -s /usr/local/bin/bash
    #echo "${BASH_VERSION}"

    # https://github.com/Homebrew/homebrew-core/blob/master/Formula/*.rb
    formulae=(
        bash-completion
        bat
        blueutil
        cmake
        colordiff
        composer
        coreutils
        curl
        diff-so-fancy
        diffutils
        fzf
        git
        git-delta
        git-gui
        glow

        # Provide `dot`, which renders the `vflow` shorthand's diagrams to PNG.
        graphviz
        grep
        lazygit
        less

        # Pin the current file's name while a git diff scrolls.
        ov
        php@8.4

        # Provide `pdftoppm` and `pdfinfo`, which Claude Code shells out to when reading a PDF.
        poppler
        pyenv
        pyenv-virtualenv
        rsync
        ruff

        # Render the bash and zsh prompts from one shared config.
        starship
        tig
        tree
        wget
    )
    casks=(
        gcloud-cli
        ghostty
        hammerspoon
    )

    bt_push "presence checks"

    # Cache installed names with one fork each instead of forking
    # `brew list --versions --formula <name>` per item (~370ms each).
    installed_formulae="$(brew list --formula)"
    installed_casks="$(brew list --cask)"
    is_installed="grep --line-regexp --quiet --fixed-strings"

    # Skip what's already installed so brew (and its auto-update) only runs when
    # there's real work to do.
    missing_formulae=()
    for formula in "${formulae[@]}"; do
        if ! $is_installed "${formula}" <<<"${installed_formulae}"; then
            missing_formulae+=("${formula}")
        fi
    done

    missing_casks=()
    for cask in "${casks[@]}"; do
        if ! $is_installed "${cask}" <<<"${installed_casks}"; then
            missing_casks+=("${cask}")
        fi
    done
    bt_pop

    bt_push "fetch dispatch (bg)"

    # Prefetch in the background while the rest of post_install runs.
    fetch_pids=()
    if [[ ${#missing_formulae[@]} -gt 0 ]]; then
        brew fetch --formula "${missing_formulae[@]}" &
        fetch_pids+=("$!")
    fi
    if [[ ${#missing_casks[@]} -gt 0 ]]; then
        brew fetch --cask "${missing_casks[@]}" &
        fetch_pids+=("$!")
    fi
    bt_pop

    bt_push "macvim --HEAD"

    # `macvim --HEAD` can't share a batch (the flag would apply to every formula).
    if ! $is_installed macvim <<<"${installed_formulae}"; then
        brew install macvim --HEAD
    fi
    bt_pop

    bt_push "diff tool git config"
    git config --global diff.tool opendiff
    git config --global difftool.prompt false
    git config --global --bool diff-so-fancy.markEmptyLines false
    git config --global --bool diff-so-fancy.stripLeadingSymbols false
    bt_pop

    bt_push "wait + install"

    # Wait for prefetch, then install in one shot per kind.
    if [[ ${#fetch_pids[@]} -gt 0 ]]; then
        wait "${fetch_pids[@]}"
    fi
    if [[ ${#missing_formulae[@]} -gt 0 ]]; then
        brew install "${missing_formulae[@]}"
    fi
    if [[ ${#missing_casks[@]} -gt 0 ]]; then
        brew install --cask "${missing_casks[@]}"
    fi
    bt_pop

    bt_push "post-install hooks"

    # TODO: Gate the fzf install hook on `[ -f ~/.fzf.bash ]` plus a grep that
    # the `~/.bashrc` snippet is already present (~700ms wasted per re-run).

    brew_prefix="$(brew --prefix)"

    # Report whether the installed keg is the one linked, read from Homebrew's
    # `var/homebrew/linked/<formula>` symlink so it costs no fork. Re-running
    # `brew link` on a linked keg only warns.
    is_linked() {
        local formula="${1}"
        local linked_keg="${brew_prefix}/var/homebrew/linked/${formula}"
        if [ ! -e "${linked_keg}" ]; then
            return 1
        fi

        # Compare inodes so an upgraded-but-unlinked keg still relinks.
        [ "${linked_keg}" -ef "${brew_prefix}/opt/${formula}" ]
    }

    # curl is keg-only; force-link so the Homebrew build wins over /usr/bin/curl.
    if ! is_linked curl; then
        brew link --force --overwrite curl
    fi

    # `--overwrite` takes the `bin/pear` symlink from any older php@N keg
    # that currently owns it (php@8.0, in practice).
    if ! is_linked php@8.4; then
        brew link --overwrite php@8.4
    fi

    # Install fzf key bindings and fuzzy completion.
    "$(brew --prefix)/opt/fzf/install" --all
    bt_pop

    bt_push "macOS defaults"

    # Disable chime sound when power is connected.
    defaults write com.apple.PowerChime ChimeOnNoHardware -bool true

    # Show all files in Finder (requires a restart of Finder: `killall Finder').
    defaults write com.apple.Finder AppleShowAllFiles true

    # Disable Control-Command-D binding.
    defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 70 '<dict><key>enabled</key><false/></dict>'
    bt_pop

    bt_push "diff-highlight ln"

    # Use diff highlight.
    homebrew_prefix="${HOMEBREW_PREFIX:-/usr/local}"
    diff_highlight_src="${homebrew_prefix}/share/git-core/contrib/diff-highlight/diff-highlight"
    diff_highlight_dst="${homebrew_prefix}/bin/diff-highlight"
    if [ -e "${diff_highlight_src}" ]; then
        ln -sf "${diff_highlight_src}" "${diff_highlight_dst}"
    fi
    bt_pop
    bt_pop # darwin section
elif [[ "${OSTYPE}" == "linux-gnu"* ]]; then
    bt_push "linux section"
    missing_apt=()
    for pkg in "${dot_star_apt_packages[@]}"; do
        if dot_star_apt_package_missing "${pkg}"; then
            missing_apt+=("${pkg}")
        fi
    done

    # Check ipython by its command, so a copy installed outside apt counts.
    if dot_star_ipython3_missing; then
        missing_apt+=("ipython3")
    fi

    if [[ ${#missing_apt[@]} -gt 0 ]]; then
        install_apt_packages "${missing_apt[@]}"
    fi
    bt_pop # linux section
fi

bt_push "ipython"
install_ipython() {
    # Run ipython by the name each platform installs it under: Ubuntu's package only ships `ipython3`.
    local ipython_command="ipython"
    if [[ "${OSTYPE}" == "darwin"* ]]; then
        if ! command -v ipython >/dev/null; then
            brew install ipython
            brew link --overwrite ipython
        fi
    elif [[ "${OSTYPE}" == "linux-gnu"* ]]; then
        ipython_command="ipython3"
    fi

    "${ipython_command}" profile create
    local config_file=~/.ipython/profile_default/ipython_config.py
    local header="# Begin dot-star ipython config."
    local footer="# End dot-star ipython config."
    local managed_lines=(
        "c.TerminalInteractiveShell.confirm_exit = False"
        "c.TerminalInteractiveShell.editing_mode = 'vi'"
        "c.TerminalInteractiveShell.editor = 'vi'"
    )

    # Drop any prior managed block AND any bare duplicates of managed lines
    # left over from when the install just `>>`-appended them every run.
    # `|`-delimited because BSD awk rejects newlines in `-v` values.
    local managed_joined
    managed_joined="$(
        IFS='|'
        echo "${managed_lines[*]}"
    )"
    local tmp_config="${config_file}.tmp"
    awk \
        -v header="${header}" \
        -v footer="${footer}" \
        -v managed="${managed_joined}" '
        BEGIN {
            n = split(managed, arr, "|")
            for (i = 1; i <= n; i++) drop[arr[i]] = 1
        }
        $0 == header { in_block = 1; next }
        $0 == footer { in_block = 0; next }
        in_block { next }
        $0 in drop { next }
        { print }
    ' "${config_file}" >"${tmp_config}" && mv "${tmp_config}" "${config_file}"

    {
        echo "${header}"
        printf '%s\n' "${managed_lines[@]}"
        echo "${footer}"
    } >>"${config_file}"
}
install_ipython
bt_pop

bt_push "pip upgrade"

# Skip an externally managed interpreter: its package manager ships pip and
# overwrites anything installed over it.
externally_managed_marker="$(python3 -c 'import sysconfig; print(sysconfig.get_path("stdlib"))')/EXTERNALLY-MANAGED"

if [[ ! -e "${externally_managed_marker}" ]]; then
    # Upgrade in place, not into the per-user site used below: a `--user` pip
    # shadows the pyenv shim with a copy pinned to one interpreter.
    if ! python3 -m pip install \
        --quiet \
        --upgrade \
        pip; then
        warn "Failed to upgrade pip" "python3 -m pip install --upgrade pip"
    fi
fi
bt_pop

bt_push "pip packages"

# Install Python packages for the shell's `python3`, on every platform. Take
# pandas with its `excel` extra: pandas ships no spreadsheet reader, so a bare
# install raises ImportError from `read_excel`.
pip_packages=(
    "pandas[excel]"
)

# Install into the per-user site directory: Homebrew and Debian mark their
# Python externally managed, and `--user` keeps clear of that prefix, which the
# override alone would touch. Let pip check presence; a satisfied run stays local.
if ! python3 -m pip install --user --break-system-packages --quiet "${pip_packages[@]}"; then
    # Quote each spec so a copy-pasted retry survives zsh globbing the `[extra]` brackets.
    printf -v quoted_pip_packages "'%s' " "${pip_packages[@]}"
    warn "Failed to install Python packages: ${pip_packages[*]}" "python3 -m pip install --user --break-system-packages ${quoted_pip_packages}"
fi
bt_pop

bt_push "git-delta config"

# Use delta as git's pager via the repo wrapper.
git config --global core.pager "${DOT_STAR_ROOT}/tools/version_control/git_pager.sh"
git config --global interactive.diffFilter "delta --color-only"
git config --global delta.keep-plus-minus-markers true
git config --global delta.line-numbers false
git config --global delta.navigate true

# Show the file path in every hunk header box, so git_pager.sh can pin the file being read while a long diff scrolls.
git config --global delta.hunk-header-style "file line-number syntax"

# Install a Monokai variant with lighter dim grays (comments, list markers, diff headers) into bat's cache, where delta reads themes; stock Monokai's grays vanish on the bright diff backgrounds. Ubuntu names the binary `batcat`.
bat_bin="bat"
if ! command -v bat >/dev/null 2>&1; then
    bat_bin="batcat"
fi

bat_themes_dir="$("${bat_bin}" --config-dir)/themes"
mkdir -p "${bat_themes_dir}"

# Remove the link the theme's old name left behind: one broken link makes `bat cache --build` skip every custom theme, so delta would quietly fall back to stock colors.
rm -f "${bat_themes_dir}/monokai-extended-readable-comments.tmTheme"
ensure_symlink "${DOT_STAR_ROOT}/tools/version_control/monokai-extended-modified.tmTheme" "${bat_themes_dir}/monokai-extended-modified.tmTheme"
"${bat_bin}" cache --build

# Bright added/removed-line backgrounds so `+`/`-` lines stand apart from context; the modified theme keeps its dimmest syntax colors legible on them.
git config --global delta.syntax-theme "monokai-extended-modified"
git config --global delta.minus-style "syntax #800000"
git config --global delta.plus-style "syntax #008000"
bt_pop

bt_push "git diff drivers"

# Name the enclosing key in each JSON hunk header, which git's default regex leaves empty for an indented key. Match only the top two levels, so a hook edit names its event (`"Stop"`), not `"hooks"`.
git config --global diff.json.xfuncname '^[[:space:]]{0,4}"[^"]*"[[:space:]]*:[[:space:]]*[[{]'
bt_pop

bt_push "gitk ignored-settings filter"

# Keep the gitk settings changed from its UI out of git status; .gitattributes binds the tracked gitk config to this filter. Set it in this repo's config only, since no other repo carries the file.
git -C "${DOT_STAR_ROOT}" config filter.gitk-ignore-listed.clean "${DOT_STAR_ROOT}/tools/version_control/ignore_listed_gitk_settings.sh %f"
bt_pop

bt_push "vim setup"

# Create backup and swap directories specified in vimrc.
mkdir -p "$HOME/.vim/backup/"
mkdir -p "$HOME/.vim/colors/"
mkdir -p "$HOME/.vim/swap/"

# Install vim themes.
ensure_symlink "${DOT_STAR_ROOT}/tools/vim/colors/railscat.vim" "${HOME}/.vim/colors/railscat.vim"
ensure_symlink "${DOT_STAR_ROOT}/tools/vim/colors/molokai.vim" "${HOME}/.vim/colors/molokai.vim"

# Configure vimrc.
ensure_symlink "${DOT_STAR_ROOT}/tools/vim/.vimrc" "${HOME}/.vimrc"

ensure_symlink "${DOT_STAR_ROOT}/tools/bash/.jshintrc" "${HOME}/.jshintrc"
bt_pop # vim setup

bt_push "ghostty setup"

# Create the config directory Ghostty reads at startup.
mkdir -p "${HOME}/.config/ghostty/"

ensure_symlink "${DOT_STAR_ROOT}/tools/ghostty/config" "${HOME}/.config/ghostty/config"
bt_pop # ghostty setup

if [[ "${OSTYPE}" == "darwin"* ]]; then
    bt_push "hammerspoon setup"

    # Splice the shipped Hammerspoon modules into the machine's own init.lua, as the rc files get their bootstrap block, rather than linking over it, so local modules survive.
    mkdir -p "${HOME}/.hammerspoon"
    setup_bootstrap "${HOME}/.hammerspoon/init.lua" "package.path = os.getenv('HOME') .. '/.dot-star/tools/hammerspoon/?.lua;' .. package.path
-- Open the port the hs command-line client talks to ahead of the modules, so one that errors on load can't keep the Claude window hooks from running Lua through it.
require('hs.ipc')
require('mirror_console_only_to_asking_cli_clients')
-- Start the reload watcher ahead of the modules too, so saving the fix for one that errors on load still reloads.
require('reload_on_config_change')
require('add_application_open_hotkeys')
require('add_fn_arrow_space_hotkeys')
require('add_new_claude_session_hotkey')
require('add_next_space_hotkey')
require('add_numbered_space_hotkeys')
require('add_toggle_bluetooth_hotkey')
require('add_toggle_dots_debug_hotkey')
require('add_toggle_terminal_hotkey')
require('add_toggle_wifi_hotkey')
require('add_window_movement_hotkeys')
require('add_wrapping_space_hotkeys')
require('dim_laptop_monitor_while_external_monitor_connected')
require('display_alternate_clock')
require('follow_closed_full_screen_space')
require('log_session_window_record_removals')
require('log_window_focus_changes')
require('notify_claude_session_windows')
require('show_space_position')" '--'
    drop_requires_shadowing_block "${HOME}/.hammerspoon/init.lua" "bootstrap"

    # Put the hs client on PATH, the link `hs.ipc.cliInstall()` would make, without needing Hammerspoon running.
    hammerspoon_cli="/Applications/Hammerspoon.app/Contents/Frameworks/hs/hs"
    if [ -e "${hammerspoon_cli}" ]; then
        ensure_symlink "${hammerspoon_cli}" "${HOMEBREW_PREFIX:-/usr/local}/bin/hs"
    fi

    bt_pop # hammerspoon setup
fi
