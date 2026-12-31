# Shortcuts

success() {
    printf '%s%s%s' \
        "$(echo -e "\x1b[32m")" \
        "${*}" \
        "$(echo -e "\x1b[39m")"
}

error() {
    printf '%s%s%s' \
        "$(echo -e "\x1b[31m")" \
        "${*}" \
        "$(echo -e "\x1b[39m")"
}

is_interactive_shell() {
    [[ "$-" =~ "i" ]]
}

display_input_prompt() {
    # Display prompt that accepts input and echo reply.
    # Usage:
    #   message="$(display_input_prompt "Enter a message:")"
    text="${1}"
    if [[ -n "${BASH_VERSION}" ]]; then
        read -p "${text} " -r
        echo "${REPLY}"
    elif [[ -n "${ZSH_VERSION}" ]]; then
        read "REPLY?${text} "
        echo "${REPLY}"
    fi
}

alias 600="\chmod 600"
alias 644="\chmod 644"
alias 700="\chmod 700"
alias 750="\chmod 750"
alias 755="\chmod 755"
alias 777="\chmod 777"
alias xsh="chmod +x *.sh"

require_watchman() {
    which watchman-make &>/dev/null
    if [[ $? -ne 0 ]]; then
        echo -e '\x1b[0;93mWARNING\x1b[0m: watchman-make required'

        if [[ "${OSTYPE}" == "darwin"* ]]; then
            set -x
            brew install watchman
            set +x
        else
            set -x
            sudo apt-get install -y watchman
            set +x
        fi
    fi
}

# Print the one directory a listing covers, or nothing when it covers several.
sole_listed_directory() {
    local directory="."
    local count=0

    for argument in "${@}"; do
        if [[ -d "${argument}" ]]; then
            directory="${argument}"
            count=$((count + 1))
        fi
    done

    if [[ "${count}" -le 1 ]]; then
        echo "${directory}"
    fi
}

# Print the names git ignores in a directory, one per line.
git_ignored_names() {
    local ls_to_use="${1}"
    local directory="${2}"

    if [[ ! -d "${directory}" ]]; then
        return
    fi

    "${ls_to_use}" --almost-all -1 --literal "${directory}" |
        git -C "${directory}" check-ignore --stdin 2>/dev/null
}

# Tag each gitignored entry of a long listing with a faint "(git ignored)",
# lined up in a column that clears the longest row it can fit on screen.
mark_git_ignored() {
    local ls_to_use="${1}"
    local directory="${2}"

    local terminal_width="${COLUMNS:-}"
    if [[ -z "${terminal_width}" ]]; then
        terminal_width="$(tput cols 2>/dev/null)"
    fi

    if [[ -z "${terminal_width}" ]]; then
        terminal_width=80
    fi

    IGNORED_NAMES="$(git_ignored_names "${ls_to_use}" "${directory}")" awk -v terminal_width="${terminal_width}" '
        BEGIN {
            count = split(ENVIRON["IGNORED_NAMES"], names, "\n")
            for (i = 1; i <= count; i++) {
                if (names[i] != "") {
                    is_ignored[names[i]] = 1
                }
            }
            tag = "(git ignored)"
        }
        {
            # Hold every row, since the tag column is only known once the
            # longest one has been seen.
            line[NR] = $0

            # Strip the color escapes so the name matches literally and the row
            # measures in visible characters.
            plain = $0
            gsub(/\033\[[0-9;]*m/, "", plain)
            width[NR] = length(plain)

            # Skip lines without the eight metadata fields a long listing has
            # (mode, links, owner, group, size, month, day, time).
            if (!match(plain, /^([^ ]+ +){8}/)) {
                next
            }
            metadata_length = RLENGTH

            # Take what follows the metadata as the name, minus the symlink
            # target and the --classify suffix.
            name = substr(plain, metadata_length + 1)
            sub(/ -> .*$/, "", name)
            sub(/[*\/@=|>]$/, "", name)

            if (name in is_ignored) {
                is_tagged[NR] = 1

                # Dim the name to match its tag, but only on a row `ls` left
                # uncolored, so an executable or symlink keeps its own color.
                if (line[NR] == plain) {
                    line[NR] = substr(plain, 1, metadata_length) "\033[2m" substr(plain, metadata_length + 1) "\033[0m"
                }
            }
        }
        END {
            # Set the tag column past the longest row, then pull it back to
            # whatever still leaves the tag room on screen.
            for (i = 1; i <= NR; i++) {
                if (width[i] > column) {
                    column = width[i]
                }
            }
            column += 2

            limit = terminal_width - length(tag)
            if (column > limit) {
                column = limit
            }

            for (i = 1; i <= NR; i++) {
                if (!is_tagged[i]) {
                    print line[i]
                    continue
                }

                # Fall back to two spaces on a row too long to reach the column.
                padding = column - width[i]
                if (padding < 2) {
                    padding = 2
                }
                printf "%s%*s\033[2m%s\033[0m\n", line[i], padding, "", tag
            }
        }
    '
}

alias_ls() {
    extra_args="${@}"
    clear

    local listed_directory
    listed_directory="$(sole_listed_directory "${@}")"

    local ls_to_use
    if [[ "${OSTYPE}" == "darwin"* ]]; then
        # GNU `ls`. Available with `brew install coreutils'.
        ls_to_use="gls"
    else
        ls_to_use="ls"
    fi

    if which "$ls_to_use" &>/dev/null; then
        "$ls_to_use" \
            --almost-all \
            --classify \
            --color=always \
            --group-directories-first \
            --hide-control-chars \
            --human-readable \
            --ignore="*.pyc" \
            --ignore=".*.swp" \
            --ignore=".DS_Store" \
            --ignore=".git" \
            --ignore=".hg" \
            --ignore=".pytest_cache" \
            --ignore=".ruff_cache" \
            --ignore=".sass-cache" \
            --ignore=".svn" \
            --ignore=".swp" \
            --ignore="__pycache__" \
            --literal \
            --time-style=locale \
            -X \
            -l \
            -v \
            ${extra_args} |
            mark_git_ignored "${ls_to_use}" "${listed_directory}"
    else
        # OS X `ls`
        ls -a -l -F -G ${extra_args}
    fi
}

conditional_l() {
    if [[ -t 0 ]]; then
        # Run `ls' when shell is interactive (e.g. "$ l").
        alias_ls "${@}"
    else
        # Run `less' when shell is non-interactive (e.g. "$ my_command | l").
        less
    fi

}
alias l="conditional_l"

alias_bak() {
    timestamp=$(date +"%Y-%m-%d_%H%M%S")

    local cp_to_use
    if which "gcp" &>/dev/null; then
        cp_to_use="gcp"
    else
        cp_to_use="cp"
    fi

    for source in "${@}"; do
        echo "source: ${source}"

        if [[ -f "${source}" ]]; then
            # Source is a file.
            filename="${source}"
            extension=$(basename "${filename##*.}")
            base_filename="${filename%.*}"
            new_filename="${base_filename}_${timestamp}.${extension}"
            if [[ ! -f "${new_filename}" ]]; then
                "$cp_to_use" --interactive --verbose "${filename}" "${new_filename}"
            else
                echo "destination \"${new_filename}\" exists"
                file "${new_filename}"
            fi
        elif [[ -d "${source}" ]]; then
            # Source is a directory.
            folder_name="${source%/}"
            new_folder_name="${folder_name}_${timestamp}"
            if [[ ! -d "${new_folder_name}" ]]; then
                "$cp_to_use" --interactive --recursive --verbose "${folder_name}" "${new_folder_name}"
            else
                echo "destination \"${new_folder_name}\" exists"
                file "${new_folder_name}"
            fi
        else
            echo "Error: source \"${source}\" is not a file or directory."
            return 1
        fi
    done
}
alias bak="alias_bak"

conditional_c() {
    # clear, cd $dir, $cat $filename [$filename ...], or clipboard
    if [[ -t 0 ]]; then
        # Keyboard input (interactive).
        param_count="${#}"

        # Call `clear' when no parameters are passed (e.g. c).
        if [[ "${param_count}" -eq 0 ]]; then
            clear
        # Call `cd $dir' when a single parameter is passed and it is a directory (e.g. c ~/dir).
        elif [[ "${param_count}" -eq 1 ]] && [[ -d "${1}" ]]; then
            cd "${1}"
        # Call `cat $filename [$filename ...]' when one or more parameters are passed (e.g. c file1.log file2.log).
        else
            pretty_cat "${@}"
        fi
    else
        # Pipe input (non-interactive).
        # Run clipboard when alias c is piped.
        clipboard
    fi
}
alias c="conditional_c"

alias ct="clear && alias_tree"

list_dirstack() {
    i=0
    for dir in $(\dirs -p | awk '!x[$0]++' | head -n 10); do
        echo " ${i}  ${dir}"
        ((i++))
    done
}
alias dirs="list_dirstack"

# pushd() wrapper retired: its digit aliases (`0`..`9` → cd into dirstack
# entries) collide with `s`'s per-worktree digit aliases, and the dirstack
# slot was unused in practice. Callers fall through to `builtin pushd`.
#pushd() {
#    if [[ "${#}" -eq 0 ]]; then
#        DIR="${HOME}"
#    else
#        DIR="${1}"
#    fi
#
#    builtin pushd "${DIR}" >/dev/null
#
#    i=0
#    for dir in $(\dirs -p | awk '!x[$0]++' | head -n 10); do
#        alias -- "${i}"="cd ${dir}"
#        ((i++))
#    done
#}
#alias "cd"="pushd"

nearest_existing_parent_directory() {
    # Print the deepest existing folder above a path, or nothing when the walk only reaches "." or "/".
    #
    # Examples:
    #   $ nearest_existing_parent_directory "tools/bash/missing_script.sh:74"
    #   tools/bash
    #
    #   $ nearest_existing_parent_directory "missing_folder/missing_file"
    #   (prints nothing)

    local candidate
    candidate="$(dirname "${1}")"
    while [[ ! -d "${candidate}" ]]; do
        candidate="$(dirname "${candidate}")"
    done

    if [[ "${candidate}" == "." ]]; then
        return
    elif [[ "${candidate}" == "/" ]]; then
        return
    fi

    echo "${candidate}"
}

better_cd() {
    # Allow cd-ing to a file's directory when a file path has been specified as the argument to cd.
    if [[ "${#}" -eq 0 ]]; then
        builtin cd
    elif [[ "${#}" -eq 1 ]]; then
        directory="${1}"
        if [[ -f "${directory}" ]]; then
            directory="$(dirname "${directory}")"
        fi

        builtin cd "${directory}" 2>/dev/null
        exit_code="${?}"

        if [[ "${exit_code}" -ne 0 ]]; then
            # Re-run the cd to surface its error and exit code when there's no
            # terminal for the fzf picker (scripts, Claude's shell), rather than
            # silently leaving the caller in the wrong directory.
            if [[ ! -t 0 ]]; then
                builtin cd "${directory}"
                return "${?}"
            fi

            # Land in the deepest existing folder of a path that runs past one (a `file.py:74` reference, a mistyped leaf).
            nearest_directory="$(nearest_existing_parent_directory "${directory}")"
            if [[ -n "${nearest_directory}" ]]; then
                echo "No such directory \"${directory}\"; went to \"${nearest_directory}\"" >&2
                builtin cd "${nearest_directory}"
                return "${?}"
            fi

            # Display list of directories to choose from when `cd' command fails.
            # Reduces errors caused by autocomplete not completing when there are
            # multiple matches like the following:
            #   $ cd folder_2022-
            #   -bash: cd: folder_2022-: No such file or directory

            # Check for directory starting with the specified directory name.
            actual_directory="$(find . -iname "${directory}*" -type d -maxdepth 1 | fzf --exit-0)"
            starts_with_exit_code="${?}"

            # On no match, check for directory containing the specified directory name.
            if [[ "${starts_with_exit_code}" -eq 1 ]]; then
                actual_directory="$(find . -iname "*${directory}*" -type d -maxdepth 1 | fzf --exit-0)"
                contains_exit_code="${?}"
            fi

            # Bail when the picker selected nothing; recursing with an empty arg
            # would `cd ""` and silently no-op.
            if [[ -z "${actual_directory}" ]]; then
                return 1
            fi

            better_cd "${actual_directory}"
        fi
    else
        # Hand flags and zsh's two-argument form (`cd -P dir`, `cd old new`) to the builtin as is.
        builtin cd "${@}"
    fi
}

conditional_cd() {
    # Allow changing directory when "cd" is called for changing the directory,
    # but also allow piping to colordiff using the "cd" alias.
    #
    # Examples:
    #   $ cd path/to/dir
    #   (Calls regular cd to change into the directory.)
    #
    #   $ wdiff original.txt changed.txt | cd
    #   (pipes wdiff result to colordiff)

    # Any path arg means a real cd, even in non-interactive shells (scripts,
    # Claude's bash subshell). Only the bare-pipe form `... | cd` (no args,
    # stdin not a tty) falls through to colordiff.
    if [[ "${#}" -gt 0 ]]; then
        better_cd "${@}"
    elif [[ -t 0 ]]; then
        better_cd
    else
        colordiff
    fi
}
alias "cd"="conditional_cd"

ask_to_create_files() {
    # FIXME: Only proceed to open files that exist or were created. (e.g. $ v foo File "foo.txt" doesn't exist. Create
    # file? n The file /path/to/foo.txt does not exist.)

    create_all_subsequent_files=false
    for filename in "${@}"; do
        # Skip parameter specified for setting cursor line position.
        if [[ "${filename}" == "+"* ]]; then
            continue
        fi

        # Not (exists and is a directory).
        if [[ ! -d "${filename}" ]]; then
            # Not (file exists).
            if [[ ! -e "${filename}" ]]; then

                if $create_all_subsequent_files; then
                    response="y"
                else
                    response="$(display_confirm_prompt_info "File \"${filename}\" doesn't exist. Create file? [y/n/a]")"
                    if [[ "${response}" =~ ^[Aa]$ ]]; then
                        create_all_subsequent_files=true
                        response="y"
                    fi
                fi

                # echo "response: ${response}"

                if [[ "${response}" =~ ^[Yy]$ ]]; then
                    # echo "creating file: ${filename}"
                    touch "${filename}"
                else
                    echo "not creating file: ${filename}"
                fi
            fi
        fi
    done
}

should_collect_more_files() {
    # Report whether "edit" should keep collecting candidate files. Collect
    # every category when "ea" was used; otherwise stop at the first category
    # that matched, so the fzf list stays narrow.
    local files_found="${1}"

    if [[ "${EDIT_SELECT_ALL}" == true ]]; then
        return 0
    fi

    if [[ "${files_found}" -eq 0 ]]; then
        return 0
    fi

    return 1
}

first_diff_line() {
    # Print the line number of a file's first changed line, so "edit" can open
    # there instead of at the top. Fall back to the first line when the file
    # has no diff to jump to (untracked, or unchanged).
    local file_path="${1}"
    local hunk_header
    local first_changed_line

    hunk_header="$(
        git diff --unified=0 -- "${file_path}" |
            \grep --max-count=1 "^@@"
    )"

    if [[ -z "${hunk_header}" ]]; then
        hunk_header="$(
            git diff --unified=0 --cached -- "${file_path}" |
                \grep --max-count=1 "^@@"
        )"
    fi

    if [[ -z "${hunk_header}" ]]; then
        echo 1
        return
    fi

    # Pull "c" out of the "@@ -a,b +c,d @@" header: the hunk's start line in
    # the working copy, or the line above the cut for a deletion-only hunk (0 at the top).
    first_changed_line="$(echo "${hunk_header}" | sed 's/^@@ -[0-9,]* +\([0-9]*\).*/\1/')"

    if [[ "${first_changed_line}" -lt 1 ]]; then
        echo 1
        return
    fi

    echo "${first_changed_line}"
}

meta_pair_base() {
    # Print the doc a ".meta.md" file pairs with, given either side of the
    # pair, so "ea" can open both side by side. Fail when either side is
    # missing on disk.
    local file_path="${1}"
    local base_path

    if [[ "${file_path}" == *.meta.md ]]; then
        base_path="${file_path%.meta.md}.md"
    elif [[ "${file_path}" == *.md ]]; then
        base_path="${file_path}"
    else
        return 1
    fi

    if [[ ! -f "${base_path}" ]]; then
        return 1
    elif [[ ! -f "${base_path%.md}.meta.md" ]]; then
        return 1
    fi

    echo "${base_path}"
}

git_status_paths() {
    # Print each path whose two-letter "git status" code matches the extended
    # regex in "${1}", one per line. Read the NUL-separated form, which never
    # quotes a path, so names with spaces or non-ASCII characters stay whole.
    local status_pattern="${1}"
    local record
    local status_code
    local is_rename_source=false

    git status --porcelain -z |
        while IFS= read -r -d '' record; do
            # Skip a rename or copy's old path, which follows as its own field.
            if $is_rename_source; then
                is_rename_source=false
                continue
            fi

            status_code="${record:0:2}"
            if [[ "${status_code}" == "R"? ]] || [[ "${status_code}" == "C"? ]]; then
                is_rename_source=true
            fi

            if [[ "${status_code}" =~ ${status_pattern} ]]; then
                echo "${record:3}"
            fi
        done
}

edit() {
    # Display an interface for selecting from a list of files to edit when no
    # file has been specified. Automatically select file when there's only one
    # file.
    if [[ $# -eq 0 ]] && is_git; then
        root_dir="$(git rev-parse --show-toplevel)"
        files_to_edit=()

        # Look for staged files.
        #  Added - "^A "
        #  Modified - "^M "
        #  Staged and modified - "^MM ".
        staged_files_result="$(git_status_paths "^(A |M |MM)$")"

        if [[ ! -z "${staged_files_result}" ]]; then
            files_to_edit+=("${staged_files_result}")
        fi

        # Look for renamed files.
        #  Renamed - "^R ".
        renamed_files_result="$(git_status_paths "^R $")"
        if [[ ! -z "${renamed_files_result}" ]]; then
            files_to_edit+=("${renamed_files_result}")
        fi

        # Look for modified files.
        if should_collect_more_files "${#files_to_edit[*]}"; then
            modified_files_result="$(git_status_paths "^ M$")"

            if [[ ! -z "${modified_files_result}" ]]; then
                files_to_edit+=("${modified_files_result}")
            fi
        fi

        # Look for files with unmerged changes.
        if should_collect_more_files "${#files_to_edit[*]}"; then
            unmerged_files_result="$(git_status_paths "^UU$")"

            if [[ ! -z "${unmerged_files_result}" ]]; then
                files_to_edit+=("${unmerged_files_result}")
            fi
        fi

        # Lastly, look for untracked files.
        if should_collect_more_files "${#files_to_edit[*]}"; then
            untracked_files_result="$(git_status_paths "^\?\?$")"

            if [[ ! -z "${untracked_files_result}" ]]; then
                files_to_edit+=("${untracked_files_result}")
            fi
        fi

        fzf_preview='
            file_path="'"${root_dir}"'/"{}
            file_diff="$(git diff --color=always "${file_path}")"
            if [[ -z "${file_diff}" ]]; then
                git diff --color=always --cached "${file_path}"
            else
                git diff --color=always "${file_path}"
            fi
        '

        # Put every candidate on its own line. Each array element holds one
        # category's newline-separated files, and "[*]" would join those blobs
        # with a space instead.
        files_to_edit_lines="$(printf "%s\n" "${files_to_edit[@]}")"
        files_to_edit_lines="$(echo "${files_to_edit_lines}" | sort | uniq)"

        # Edit every candidate file directly when "ea" was used; otherwise show
        # fzf to pick which files to edit.
        if [[ "${EDIT_SELECT_ALL}" == true ]]; then
            result="${files_to_edit_lines}"
        else
            result="$(
                echo "${files_to_edit_lines}" |
                    fzf \
                        --exit-0 \
                        --info="hidden" \
                        --multi \
                        --preview-window="up:100" \
                        --preview="${fzf_preview}" \
                        --select-1
            )"

            return_code="${?}"

            # Stop edit when canceled.
            # "130 Interrupted with CTRL-C or ESC"
            if [[ "${return_code}" -eq 130 ]]; then
                echo "(canceled)"
                return
            fi
        fi

        # Show notice when no file was selected.
        if [[ -z "${result}" ]]; then
            echo "(no file selected)"
        fi

        # Open files from the git root directory since the paths returned will
        # be relative to the git root diretory.
        pushed_dir=false
        if [[ ! -z "${result}" ]] && [[ "${PWD}" != "${root_dir}" ]]; then
            pushd "${root_dir}"
            pushed_dir=true
        fi

        # Open each file at its first changed line through the editor's own CLI;
        # "open -a" takes no line number.
        editor_cli="/Applications/${MY_OPEN_EDITOR}/Contents/Resources/app/bin/code"

        if [[ ! -z "${result}" ]] && [[ -x "${editor_cli}" ]]; then
            opened_pairs=""
            echo "${result}" | while read -r file_to_edit; do
                # Open a ".meta.md" file and its doc as one side-by-side diff
                # when "ea" was used, skipping a pair's second member.
                # Keep the editor off the loop's stdin, or it swallows the file names.
                if [[ "${EDIT_SELECT_ALL}" == true ]] && pair_base="$(meta_pair_base "${file_to_edit}")"; then
                    if [[ "${opened_pairs}" == *$'\n'"${pair_base}"$'\n'* ]]; then
                        continue
                    fi

                    opened_pairs+=$'\n'"${pair_base}"$'\n'
                    "${editor_cli}" --diff "${pair_base}" "${pair_base%.md}.meta.md" </dev/null
                else
                    "${editor_cli}" --goto "${file_to_edit}:$(first_diff_line "${file_to_edit}")" </dev/null
                fi
            done
        else
            # Pass one argument per line, so a path with spaces stays whole.
            editor_args=()
            while IFS= read -r file_to_edit; do
                editor_args+=("${file_to_edit}")
            done <<<"${result}"
            open -a "${MY_OPEN_EDITOR}" "${editor_args[@]}"
        fi

        if $pushed_dir; then
            popd
        fi
    else
        # Ask to create the file if it doesn't exist.
        ask_to_create_files "${@}"

        open -a "${MY_OPEN_EDITOR}" "${@}"
    fi
}
alias e="edit"

edit_all() {
    # Edit every candidate file without prompting for fzf selection.
    EDIT_SELECT_ALL=true edit "${@}"
}
alias ea="edit_all"

alias_grep() {
    if [[ -t 0 ]]; then
        # Run grep with line numbers when shell is interactive (e.g.
        # "$ grep ...").
        command grep \
            --binary-files="without-match" \
            --color \
            --exclude-dir=".git" \
            --exclude-dir=".hg" \
            --exclude-dir=".pytest_cache" \
            --exclude-dir=".svn" \
            --exclude-dir="chunks" \
            --exclude-dir="node_modules" \
            --exclude-dir="vendor" \
            --exclude-dir="worktrees" \
            --exclude=".phpunit.result.cache" \
            --line-number \
            "$@"
    else
        # Run grep with line numbers even when shell is non-interactive (e.g.
        # "$ my_command | grep ...").
        command grep \
            --binary-files="without-match" \
            --color \
            --exclude-dir=".git" \
            --exclude-dir=".hg" \
            --exclude-dir=".pytest_cache" \
            --exclude-dir=".svn" \
            --exclude-dir="chunks" \
            --exclude-dir="node_modules" \
            --exclude-dir="vendor" \
            --exclude-dir="worktrees" \
            --exclude=".phpunit.result.cache" \
            --line-number \
            "$@"
    fi
}
alias grep="alias_grep"

conditional_h() {
    if [[ -f "${1}" ]]; then
        # Run `head' when given a file (e.g. "$ h output.log").
        head "${@}"
    else
        # Run `history' otherwise (e.g. "$ h").
        history "${@}"
    fi
}
alias h="conditional_h"

conditional_j() {
    if [[ -t 0 ]]; then
        # Run `jobs' when shell is interactive (e.g. "$ jobs").
        jobs "${@}"
    else
        # Run `jq' when shell is non-interactive (e.g. "$ cat response.json | jq").
        alias_jq
    fi
}
alias j="conditional_j"

alias o="alias_open"
alias oo="alias_open ."

fin() {
    if [[ "${OSTYPE}" == "darwin"* ]]; then
        osascript -e 'display notification "" with title "Done"'
    else
        terminal-notifier -message "" -title "Done" 2>/dev/null
        if [[ $? -eq 127 ]]; then
            notify-send --expire-time=1000 "Done $(date)"
        fi
    fi
}

bell() {
    # Ring the terminal bell, passing piped input through unchanged.
    # Usage:
    #   $ long_command; bell
    #   $ long_command | bell
    if [[ ! -t 0 ]]; then
        # Pass piped input through to stdout before ringing (e.g. "$ make | bell").
        cat
    fi

    printf '\a'
}

case_sensitive_search() {
    param_count="${#}"

    # Fall back to `s' when no parameters are passed.
    if [[ "${param_count}" -eq 0 ]]; then
        conditional_s

    # Search by keyword (e.g. `s keyword').
    elif [[ "${param_count}" -eq 1 ]]; then
        keyword="${1}"

        set -x
        grep \
            --dereference-recursive \
            "${keyword}" . "${@:2}"
        set +x

    # Search by extension + keyword (e.g. `s ext keyword').
    elif [[ "${param_count}" -eq 2 ]]; then
        extension="${1}"
        keyword="${2}"

        set -x
        grep \
            --include="*.${extension}" \
            --dereference-recursive \
            "${keyword}" . "${@:3}"
        set +x

    fi
}
alias ss="case_sensitive_search"

case_sensitive_search_edit() {
    param_count="${#}"
    if [[ "${param_count}" -eq 0 ]]; then
        return
    else
        # Search by keyword and edit (e.g. `sse keyword').
        if [[ "${param_count}" -eq 1 ]]; then
            keyword="${1}"
            results=$(grep --dereference-recursive --files-with-matches "${keyword}" . "${@:2}")
        # Search by extension + keyword and edit (e.g. `sse ext keyword').
        elif [[ "${param_count}" -eq 2 ]]; then
            extension="${1}"
            keyword="${2}"
            results=$(grep --dereference-recursive --files-with-matches --include="*.${extension}" "${keyword}" . "${@:3}")
        fi

        open_files "${results}"
    fi
}
alias sse="case_sensitive_search_edit"

case_insensitive_search() {
    param_count="${#}"

    # Search by keyword (e.g. `s keyword').
    if [[ "${param_count}" -eq 1 ]]; then
        keyword="${1}"

        set -x
        grep \
            --ignore-case \
            --dereference-recursive \
            "${keyword}" . "${@:2}"
        set +x

    # Search by extension + keyword (e.g. `s ext keyword').
    elif [[ "${param_count}" -eq 2 ]]; then
        extension="${1}"
        keyword="${2}"

        set -x
        grep \
            --ignore-case \
            --include="*.${extension}" \
            --dereference-recursive \
            "${keyword}" . "${@:3}"
        set +x

    fi
}
alias si="case_insensitive_search"

conditional_s() {
    param_count="${#}"
    if [[ "${param_count}" -eq 0 ]]; then
        # Clear a gitk config size change git status would misreport as an edit, whichever way gitk was launched.
        gitk_refresh_index

        # Show version control status when no parameters are passed.
        rc_status
        rc_push_guard_stamp

    else
        case_insensitive_search "${@}"
    fi
}
alias s="conditional_s"

# Rerun `s` each second and redraw only when its output changes. Poll rather
# than watch files: staging and commits touch only `.git/`, which watchman
# never reports.
watch_status() {
    local current
    local frame
    local key
    local previous=""
    local spinner_frames=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)

    while :; do
        # Skip git's optional index lock so polling never collides with a commit.
        current="$(
            export GIT_OPTIONAL_LOCKS=0
            conditional_s 2>&1
        )"
        if [[ "${current}" != "${previous}" ]]; then
            # Erase the spinner before redrawing.
            printf '\r\033[K'
            printf '%s\n' "${current}"
            previous="${current}"
        fi

        # Spin one lap of frames as the wait between polls, so the screen shows it's live.
        for frame in "${spinner_frames[@]}"; do
            printf '\r\033[2m%s\033[0m' "${frame}"

            # Wait out each frame on a keypress read, so `q` quits without Ctrl-C.
            key=""
            if [[ -n "${ZSH_VERSION}" ]]; then
                read -k 1 -s -t 0.1 key
            elif [[ "${BASH_VERSINFO[0]}" -ge 4 ]]; then
                read -n 1 -s -t 0.1 key
            else
                # Sleep instead on macOS's bash 3.2, whose `read` rejects a fractional timeout.
                sleep 0.1
            fi

            case "${key}" in
            "q" | "Q")
                # Erase the spinner so the prompt lands on a clean line.
                printf '\r\033[K'
                return
                ;;
            esac
        done
    done
}
alias ws="watch_status"

case_insensitive_search_edit() {
    param_count="${#}"
    if [[ "${param_count}" -eq 0 ]]; then
        return
    else
        # Search by keyword and edit (e.g. `se keyword').
        if [[ "${param_count}" -eq 1 ]]; then
            keyword="${1}"
            results=$(grep --dereference-recursive --files-with-matches --ignore-case "${keyword}" . "${@:2}")
        # Search by extension + keyword and edit (e.g. `se ext keyword').
        elif [[ "${param_count}" -eq 2 ]]; then
            extension="${1}"
            keyword="${2}"
            results=$(grep --dereference-recursive --files-with-matches --ignore-case --include="*.${extension}" "${keyword}" . "${@:3}")
        fi

        open_files "${results}"
    fi
}

conditional_se() {
    if [[ "${#}" -eq 0 ]]; then
        quilt series "${@}"
    else
        case_insensitive_search_edit "${@}"
    fi
}
alias se="conditional_se"

case_sensitive_search_python() {
    if [[ -z "${1}" ]]; then
        return
    fi
    set -x
    grep -R --include="*.py" "${1}" . "${@:2}"
    set +x
}
alias spy="case_sensitive_search_python"

case_insensitive_search_python() {
    if [[ -z "${1}" ]]; then
        return
    fi
    set -x
    grep -Ri --include="*.py" "${1}" . "${@:2}"
    set +x
}
alias sipy="case_insensitive_search_python"

# Print hidden files.
alias_tree() {
    command tree \
        -a \
        --dirsfirst \
        -F \
        -I ".git" \
        -I "__pycache__" \
        -I "node_modules" \
        "$@"
}
alias tree="alias_tree"
alias t="alias_tree"

alias_top() {
    if ! which htop &>/dev/null; then
        if [[ "$OSTYPE" == "linux-gnu"* ]]; then
            set -x
            sudo apt-get install -y htop
            set +x
        fi
    fi

    if which htop &>/dev/null; then
        htop --sort-key=PERCENT_MEM
    else
        command top -o cpu
        if [[ $? -ne 0 ]]; then
            command top
        fi
    fi
}
alias top="alias_top"

alias addrepo="sudo add-apt-repository"
alias autoclean="sudo apt-get autoclean"
alias autoremove="sudo apt-get autoremove"
alias clean="sudo apt-get clean"
alias distupgrade="sudo apt-get dist-upgrade"
alias upgrade="sudo apt-get upgrade"
alias reboot="sudo shutdown -r now"

quit() {
    # Quit Terminal when the last tab is closed.
    if [[ "${TERM_PROGRAM}" == "Apple_Terminal" ]]; then
        quit_terminal_when_no_terminals_remain() {
            osascript -e 'tell application "Terminal" to if running and (count every tab of every window whose tty is not "'"$(tty)"'") is 0 then quit' &
        }
        trap quit_terminal_when_no_terminals_remain EXIT
    fi
    exit
}

conditional_x() {
    if [[ "${#}" -eq 0 ]]; then
        # Hop to the next session in line right away rather than once the Space closes, so the switch feels instant.
        ~/.dot-star/ai/claude/follow_closed_full_screen_space.sh "now"

        # Quit as no parameters were passed.
        quit
    else
        # Make files executable when all parameters passed are files.
        all_are_files=true
        for filename in "${@}"; do
            if [[ ! -f "${filename}" ]]; then
                echo -e "\033[38;5;208mWarning:\033[0m \"${filename}\" is not a file."
                all_are_files=false
            fi
        done

        if ! $all_are_files; then
            echo "Error: Not all specified parameters are files. Stopping."
            return 1
        else
            for filename in "${@}"; do
                echo "+x ${filename}"
                chmod +x "${filename}"
            done
        fi
    fi
}
alias x="conditional_x"

conditional_q() {
    if [[ "${#}" -eq 0 ]]; then
        quit
    else
        quilt "${@}"
    fi
}
alias q="conditional_q"

alias_open() {
    # Open this Claude session's tmp dir when run as `!o` inside Claude Code.
    if [[ "${#}" -eq 0 && -n "${CLAUDE_CODE_SESSION_ID}" ]]; then
        source "${HOME}/.dot-star/ai/files/Users/user/.claude/hooks/claude_session_dir.inc.sh"
        open "$(claude_session_dir "${CLAUDE_CODE_SESSION_ID}")"
    # Open current directory when no path is specified.
    elif [[ "${#}" -eq 0 ]]; then
        open . &>/dev/null
        if [[ "${?}" -ne 0 ]]; then
            nautilus .
        fi
    else
        open "${@}" &>/dev/null
        if [[ "${?}" -ne 0 ]]; then
            nautilus "${@}"
        fi
    fi
}

# List network interfaces on macOS, which has no `ip`; Linux keeps its own `ip`.
if [[ "${OSTYPE}" == "darwin"* ]]; then
    alias ip="/sbin/ifconfig"
fi

alias dotfiles="dotstar"
alias dotstar="cd ${HOME}/.dot-star && l"
alias ds="dotstar"
alias ".*"="dotstar"
alias extra="edit ${HOME}/.dot-star/tools/bash/extra.sh"
alias extra-local="extralocal"
alias extralocal="edit ${HOME}/.dot-star/tools/bash/extra.local.sh"
alias hosts="sudo vim /etc/hosts"
alias known_hosts="vim ${HOME}/.ssh/known_hosts"
alias sshconfig="vim ${HOME}/.ssh/config"

alias aliases="vim ${HOME}/.dot-star/tools/bash/.aliases.sh"
alias bashprofile="vim ${HOME}/.bash_profile"
alias bashrc="vim ${HOME}/.bashrc"
alias inputrc="vim ${HOME}/.inputrc"
alias screenrc="vim ${HOME}/.screenrc"

if [[ "${SHELL}" == *"/bash" ]]; then
    alias +w="chmod +w"
    alias +x="chmod +x"
fi

du() {
    # Dereference command-line symlinks so `du <symlink>` reports the
    # target's size, not the link's. Internal symlinks inside the tree
    # stay as links to avoid double-counting.
    command du --dereference-args "${@}"
}

large_files() {
    # Install dust on first use, so hosts like servers get it without a post-install step.
    if ! which dust &>/dev/null; then
        if [[ "${OSTYPE}" == "darwin"* ]]; then
            set -x
            brew install dust
            set +x
        else
            set -x
            sudo apt-get install --yes du-dust
            set +x
        fi
    fi

    dust "${@}"
}
alias large="large_files"

slugify() {
    if [[ "${#}" -eq 0 ]]; then
        read stdin
    else
        stdin="${*}"
    fi

    script="
import re
import sys
import unicodedata

value = sys.stdin.read().rstrip()
value = unicodedata.normalize('NFKC', value)
value = re.sub(r'[^\w\s-]', '', value.lower())
print(re.sub(r'[-\s]+', '-', value).strip('-_'))
"
    echo "${stdin}" | python3 -c "${script}"
}
alias slug="slugify"

slugify_mv() {
    for filename in "${@}"; do
        new_filename=$(slugify "${filename}")
        if [[ "${new_filename}" != "${filename}" ]]; then
            # TODO: Ensure destination doesn't exist. Append the first available number to file name if needed.
            # TODO: Display result file rename without asking for confirmation.
            message='Rename "'${filename}'" to "'${new_filename}'"? [y/n]'
            response="$(display_confirm_prompt_caution "${message}")"
            echo
            if [[ $response =~ ^[Yy]$ ]]; then
                mv "${filename}" "${new_filename}"
            fi
        else
            echo "${filename} OK"
        fi
    done
}
alias smv="slugify_mv"

pdf_remove_password() {
    # Remove password from one or more pdf files.
    # @usage: pdf_remove_password file.pdf
    # @usage: echo "thepassword" | pdf_remove_password file.pdf

    if ! which "qpdf" &>/dev/null; then
        set -x
        brew install qpdf
        set +x
    fi

    green=$(tput setaf 64)
    red=$(tput setaf 124)

    read -r -s -p "enter pdf password: " "password"
    echo
    for filename in "$@"; do
        in="${filename}"
        out=$(echo "${in}" | perl -pe 's/^(.*)(\.pdf)$/\1_passwordless.pdf/')
        qpdf --decrypt --password="${password}" "${in}" "${out}"
        if [[ $? -eq 0 ]]; then
            echo -e "${red}- ${in}"
            echo -e "${green}+ ${out}"

            # rm -v "${in}"
        fi
    done
}
alias remove_pdf_password="pdf_remove_password"

change_mac_address() {
    current_mac_address=$(ifconfig en0 | \grep ether | perl -pe 's/^\s+ether (.*) /\1/')
    echo -e "\033[31m-${current_mac_address}\033[0m"

    new_mac_address=$(openssl rand -hex 6 | sed 's/\(..\)/\1:/g; s/.$//')
    echo -e "\033[32m+${new_mac_address}\033[0m"

    sudo ifconfig en0 ether "${new_mac_address}"

    current_mac_address=$(ifconfig en0 | \grep ether | perl -pe 's/^\s+ether (.*) /\1/')
    if ! [[ $new_mac_address == $current_mac_address ]]; then
        echo "DIFFERENCE FOUND"
        echo "expected ${new_mac_address}"
        echo "got      ${current_mac_address}"
    fi

    sudo ifconfig en0 down
    sudo ifconfig en0 up
}

alias_chmod() {
    option_found=false
    for param in "${@}"; do
        if [[ "${param}" == "-"* ]] || [[ "${param}" == "+"* ]]; then
            option_found=true
            break
        fi
    done

    # Run chmod when any option is specified.
    if $option_found; then
        command chmod "${@}"

    # Display file mode bits for all files specified.
    else
        for filename in "${@}"; do
            file_mode_bits="$(gstat --format "%a" "${filename}")"
            echo -e "${file_mode_bits}\t${filename}"
        done
    fi
}
alias chmod="alias_chmod"

find_files_by_keyword() {
    if [[ -t 1 ]]; then
        interactive=true
    else
        interactive=false
    fi

    # Find files with path containing the specified keyword (e.g. `f keyword').
    keyword="${1}"
    if [[ -z "${keyword}" ]]; then
        if $interactive; then
            echo "Search is empty"
        fi
    else
        if $interactive; then
            echo "Searching paths and filenames containing \"*${keyword}*\":" |
                \grep --color --ignore-case "${keyword}"
        fi

        set -x
        find . \
            \( \
            -path "*/__pycache__" \
            -o -path "/__pycache__/" \
            -o -iname "*.pyc" \
            -o -path "*/worktrees" \
            \) \
            -prune \
            -o \
            \( \
            -type "f" \
            -o -type "l" \
            \) \
            -ipath "*${keyword}*" \
            -print |
            \grep --color --ignore-case "${keyword}"
        set +x
    fi
}

conditional_f() {
    # Run fg when no parameters are passed, otherwise find files with path containing the specified keyword.
    if [[ $# == 0 ]]; then
        fg
    else
        # Find files by keyword.
        find_files_by_keyword "${@}"
    fi
}
alias f="conditional_f"

find_and_edit() {
    param_count="${#}"
    if [[ "${param_count}" -eq 0 ]]; then
        return
    else
        # Find files by keyword and edit (e.g. `fe keyword').
        keyword="${1}"
        set -x
        results=$(
            find . \
                \( \
                -path "*/__pycache__" \
                -o -path "/__pycache__/" \
                -o -iname "*.pyc" \
                -o -path "*/worktrees" \
                \) \
                -prune \
                -o \
                -type "f" \
                -ipath "*${keyword}*" \
                -print |
                \grep --color --ignore-case "${keyword}"
        )
        set +x
        open_files "${results}"
    fi
}
alias fe="find_and_edit"

un() {
    filename="${1}"
    script="
import os
import sys


filename = sys.stdin.read().rstrip()
command = ''
if filename.endswith('.zip'):
    command = 'unzip'
elif filename.endswith(('.tar.bz2', '.tar.gz', '.tar.xz',)):
    command = 'tar xvf'
elif filename.endswith('.gz'):
    command = 'gunzip'
if command:
    print(command)
else:
    sys.exit(1)
"
    command=$(echo "${filename}" | python -c "${script}")
    if [[ "${?}" -ne 0 ]]; then
        echo "Error: unknown extension (filename=${filename})"
    else
        echo "command: ${command}"
        ${command} "${1}"
    fi
}

get_file_info() {
    if [[ "${#}" -eq 1 ]]; then
        response=$(command type "${1}" 2>/dev/null)
        if [[ $? -eq 0 ]]; then
            script=$(
                cat <<"EOF"
try:
    from shlex import quote
except ImportError:
    from pipes import quote
import re
import sys

response = sys.stdin.read().rstrip()
match = re.match(r".* is aliased to \`([\w]+)'", response)
if match is not None:
    print('builtin type {0}'.format(quote(match.group(1))))
EOF
            )
            cmd=$(echo "${response}" | python -c "${script}")
            if [[ ! -z "${cmd}" ]]; then
                ${cmd}
                return
            fi
        fi

        file_size=$(printf "%'d" $(gstat --printf="%s" "${1}"))
        echo "$($(which file) "${1}") (${file_size} bytes)"
        if [[ "${1}" == *.mp3 ]]; then
            # command -v ffmpeg >/dev/null 2>&1 && ffmpeg -i "${1}" 2>&1 | \grep "Duration: "

            info=$(afinfo "${1}" | grep "estimated duration: ")
            python - <<EOF
import datetime
import re
info = """${info}"""
seconds = float(re.match('.*?(\d+\.\d+).*?', info).group(1))
print(str(datetime.timedelta(seconds=round(seconds))))
EOF
        fi
    else
        command file "$@"
    fi
}
alias file="get_file_info"

# Comment to because it's messing up code completion.
# Temporarily disable alias "type" as it makes bash-completion slow.
# alias type="get_file_info"
alias ty="get_file_info"

is_ssh() {
    if [[ -n "$SSH_CLIENT" ]] || [[ -n "$SSH_TTY" ]]; then
        # Using ssh.
        return 0
    fi

    # Not using ssh.
    return 1
}

serve_dir() {
    port="8080"
    response="$(display_confirm_prompt_caution "Are you sure you want to serve the current directory over port ${port}? [y/n]")"
    echo
    if [[ $response =~ ^[Yy]$ ]]; then
        echo "http://localhost:${port}/"
        set -x
        python -m SimpleHTTPServer "${port}"
        set +x
    fi
}

run_watchman() {
    loop="${1}"
    pattern_to_watch="${2}"
    cmd_to_run="${3}"
    quiet="${4:-false}"
    run_once_first="${5}"

    # Resolve symlinks, since watchman refuses a directory reached through one.
    if ! dir_to_watch="$(realpath "${6}")"; then
        return 1
    fi

    if ! ${quiet}; then
        echo "run_watchman"
        echo "  loop: ${loop}"
        echo "  dir_to_watch: ${dir_to_watch}"
        echo "  pattern_to_watch: ${pattern_to_watch}"
        echo "  cmd_to_run: ${cmd_to_run}"
        echo "  run_once_first: ${run_once_first}"
    fi

    i=0
    watchman_exit_code="0"
    skip_wait="${run_once_first}"
    while :; do
        if ${skip_wait}; then
            # Run the command once before waiting, so its current output shows without a save first.
            skip_wait=false
            response=""
            watchman_exit_code="0"
        else
            # set -x
            response="$(
                watchman-wait \
                    --max-events="1" \
                    --pattern "${pattern_to_watch}" \
                    --relative "${dir_to_watch}" \
                    -- \
                    "${dir_to_watch}" \
                    2>&1
            )"
            watchman_exit_code="${?}"

            # set +x
        fi

        # Detect when permission is denied even though exit code is unexpectedly 0.
        # Error message: "watchman: watchman command error:
        # std::__1::system_error: open: /path/to/dir: Operation not permitted".
        if [[ "${response}" == *"Operation not permitted" ]]; then
            echo "Error running watchman."
            echo

            echo "Response:"
            echo "${response}"
            echo ""

            echo "exit code: ${watchman_exit_code}"
            echo

            echo "Maybe try the following to fix the \"Operation not permitted\" error:"
            echo "  brew uninstall watchman"
            echo "  brew install watchman"
            echo "  watchman shutdown-server"
            echo "  watchman watch-del-all"
            echo

            break
        fi

        if [[ "${watchman_exit_code}" -ne 0 ]]; then
            echo "Error running watchman."
            echo

            echo "${response}"
            echo "exit code: ${watchman_exit_code}"
            echo

            break
        fi

        file_changed="${response}"

        # Ignore changes to files starting with periods (e.g. cache files like ".phpunit.result.cache" that could cause
        # an endless loop).
        if [[ "${file_changed}" == "."* ]]; then
            continue
        fi

        # "0 is returned after successfully waiting for event(s)".
        if [[ "${watchman_exit_code}" -eq 0 ]]; then
            if ! ${quiet}; then
                cols="$(tput cols)"
                echo "$(bash -c "printf -- '=%.0s' {1..${cols}}")"
            fi
            clear

            bash -c "${cmd_to_run}"
            command_exit_code="${?}"

            if ! ${quiet}; then
                # Calculate width of line separator between each command execution
                # and right before printing the separator to account for resizing.
                cols="$(tput cols)"

                if [[ $((i % 4)) -eq 0 ]]; then
                    sep="$(bash -c "printf -- '-%.0s' {1..${cols}}")"
                elif [[ $((i % 4)) -eq 1 ]]; then
                    sep="$(bash -c "printf -- '\%.0s' {1..${cols}}")"
                elif [[ $((i % 4)) -eq 2 ]]; then
                    sep="$(bash -c "printf -- '|%.0s' {1..${cols}}")"
                elif [[ $((i % 4)) -eq 3 ]]; then
                    sep="$(bash -c "printf -- '/%.0s' {1..${cols}}")"
                fi

                if [[ "${command_exit_code}" -ne 0 ]]; then
                    error "${sep}"
                    echo -e "\\033[4;31mError:\\033[0m exit code ${command_exit_code}"
                    echo -e "\\033[34mCommand:\\033[0m \`${cmd_to_run}'"
                else
                    success "${sep}"
                fi
            fi
        fi

        if ! $loop; then
            # echo "not a loop; breaking"
            break
        fi

        # echo "sleeping"
        sleep 1

        # echo "done sleeping"

        ((i += 1))
    done

    # echo "done running watchman"
    return "${watchman_exit_code}"
}

get_command_for_file_type() {
    # Add prefix to command based on file name extension.
    python_script=$(
        cat <<'EOF'
import os
try:
    from shlex import quote
except ImportError:
    from pipes import quote
import sys

command_or_file_name = sys.argv[1]
if os.path.isfile(command_or_file_name):
    file_name = command_or_file_name
    _, file_extension = os.path.splitext(file_name)
    filepath = os.path.abspath(file_name)
    cmd = ''
    if file_extension == '.sh':
        cmd = 'bash {0}'.format(quote(file_name))
    elif file_extension == '.go':
        cmd = 'go run {0}'.format(quote(file_name))
    elif file_extension == '.js':
        cmd = 'node {0}'.format(quote(file_name))
    elif file_extension == '.php':
        cmd = 'php {0}'.format(quote(file_name))
    elif file_extension == '.py':
        cmd = 'python3 {0}'.format(quote(file_name))
else:
    cmd = command_or_file_name
print(cmd)
EOF
    )
    cmd_to_run=$(python -c "${python_script}" "${command_or_file_name}")
    echo "${cmd_to_run}"
}

watch_dir() {
    # Watch the current directory for changes and run a command.
    # Usage:
    #   $ watch_dir "bash file_changed.sh"
    #   $ watch_dir script.sh
    #   $ watch_dir script.go
    #   $ watch_dir script.js
    #   $ watch_dir script.php
    #   $ watch_dir script.py
    #   $ watch_dir --quiet "bash file_changed.sh"
    #   $ while :; do watch_dir; my_alias; done
    #   $ while :; f5_pos="482,425"; do wd; cur_pos="$(cliclick p)"; cliclick "dc:${f5_pos}"; cliclick "c:${cur_pos}"; sleep 1; done
    require_watchman

    quiet=false
    if [[ "${1}" == "--quiet" ]]; then
        quiet=true
        shift
    fi

    # Watch the current directory and return on change when no parameters are
    # specified.
    if [[ $# -eq 0 ]]; then
        loop=false
        pattern_to_watch='**'
        cmd_to_run=""

    # Watch the current directory and run the specified command (parameter 1)
    # when one parameter is specified.
    elif [[ $# -eq 1 ]]; then
        loop=true

        # Watch with the recursive "**" glob and skip period-prefixed files in
        # the loop, since a cache file like ".phpunit.result.cache" would retrigger
        # endlessly; '[!\.]*' skips those but misses files inside directories.
        pattern_to_watch='**'
        command_or_file_name="${1}"
        cmd_to_run="$(get_command_for_file_type "${command_or_file_name}")"
    else
        echo "Error: 1 parameter required"
        return
    fi

    run_watchman "${loop}" "${pattern_to_watch}" "${cmd_to_run}" "${quiet}" false "."
}
alias wd="watch_dir"

alias_watch_file() {
    # Watch a file for changes and run a command.
    # Usage:
    #   $ watch_file file_to_watch.log "bash file_changed.sh"
    #   $ watch_file "bash file_changed.sh"
    #   $ watch_file script.sh
    #   $ watch_file script.go
    #   $ watch_file script.js
    #   $ watch_file script.php
    #   $ watch_file script.py
    #   $ watch_file --quiet file_to_watch.md "clear; glow file_to_watch.md"
    require_watchman

    quiet=false
    if [[ "${1}" == "--quiet" ]]; then
        quiet=true
        shift
    fi

    # Watch the specified file (parameter 1) only for changes and run its
    # related command when only one parameter is specified.
    if [[ $# -eq 1 ]]; then
        loop=true
        pattern_to_watch="${1}"
        command_or_file_name="${1}"
        cmd_to_run="$(get_command_for_file_type "${command_or_file_name}")"

    # Watch the specified pattern (parameter 1) for changes and run the
    # specified command (parameter 2) when two parameters are specified.
    elif [[ $# -eq 2 ]]; then
        loop=true
        pattern_to_watch="${1}"
        cmd_to_run="${2}"

    else
        echo "Error: 1 or 2 parameters required"
        return
    fi

    # Ensure pattern uses a relative path. Without this, specifying an absolute file path as the pattern to watch won't
    # trigger changes.
    #
    # From `watchman-wait --help':
    #   "Patterns are applied by the watchman server and are matched against the root-relative paths"
    #
    # For example:
    #   Doesn't work:
    #   $ cd ~/Projects
    #   $ watchman-wait --max-events=1 --pattern /Users/user/Projects/project/src/parse.php -- .
    #
    #   Works:
    #   $ cd ~/Projects
    #   $ watchman-wait --max-events=1 --pattern project/src/parse.php -- .
    if [[ "${pattern_to_watch}" == "${PWD}/"* ]]; then
        # echo "pattern is root"
        # echo "current directory is ${PWD}"
        # echo "          pattern is ${pattern_to_watch}"
        pattern_to_watch_before="${pattern_to_watch}"
        pattern_to_watch_after="${pattern_to_watch/$PWD\//}"

        # diff_strings_like_files "${pattern_to_watch_before}" "${pattern_to_watch_after}"

        pattern_to_watch="${pattern_to_watch_after}"
        dir_to_watch="."

    # Watch an absolute path outside the current directory from its own directory, matched by file name, since
    # watchman matches patterns against paths relative to the watched directory.
    elif [[ "${pattern_to_watch}" == "/"* ]]; then
        dir_to_watch="$(dirname "${pattern_to_watch}")"
        pattern_to_watch="$(basename "${pattern_to_watch}")"
    else
        echo "pattern is not root"
        dir_to_watch="."
    fi

    run_watchman "${loop}" "${pattern_to_watch}" "${cmd_to_run}" "${quiet}" true "${dir_to_watch}"
}
alias watch_file="alias_watch_file"
alias wf="alias_watch_file"

alias watch_del_all="watchman watch-del-all"
alias wda="watchman watch-del-all"

alias watch_list="watchman watch-list"
alias wl="watchman watch-list"

checksum() {
    filename="${1}"
    echo -e "\nmd5sum:"
    md5sum "${filename}"

    echo -e "\nsha1sum:"
    sha1sum "${filename}"

    echo -e "\nsha224sum:"
    sha224sum "${filename}"

    echo -e "\nsha256sum:"
    sha256sum "${filename}"

    echo -e "\nsha384sum:"
    sha384sum "${filename}"

    echo -e "\nsha512sum:"
    sha512sum "${filename}"
}

alias m="md5sum"

ipython_wrapper() {
    ipython \
        --TerminalInteractiveShell.confirm_exit="False" \
        --TerminalInteractiveShell.editing_mode="vi" \
        --TerminalInteractiveShell.editor="vi"
}
alias ipy="ipython_wrapper"
alias py="python"

edit_extension_files() {
    files_to_edit=()

    # Open background.js.
    background_results=$(find . -iname "background.js" | head -1)
    if [[ ! -z "${background_results}" ]]; then
        echo "background_results: ${background_results}"
        files_to_edit+=("${background_results}")
    fi

    # Open JavaScript files.
    javascript_results=()
    while IFS= read -r line; do
        javascript_results+=("${line}")
    done < <(find . -iname "*.js" ! -path "*/node_modules/*")
    if ((${#javascript_results[@]} > 0)); then
        echo "javascript_results:"
        printf '%s\n' "${javascript_results[@]}"
        files_to_edit+=("${javascript_results[@]}")
    fi

    # Open style.scss or style.css in a child directory.
    style_results=$(find . -iname "style.scss" | head -1)
    scss_found=false
    if [[ -z "${style_results}" ]]; then
        style_results=$(find . -iname "style.css" | head -1)
    else
        scss_found=true
    fi
    if [[ ! -z "${style_results}" ]]; then
        echo "style_results: ${style_results}"
        files_to_edit+=("${style_results}")
    fi

    # Open style.scss or style.css in a child directory.
    manifest_results=$(find . -iname "manifest.json" | head -1)
    if [[ ! -z "${manifest_results}" ]]; then
        echo "manifest_results: ${manifest_results}"
        files_to_edit+=("${manifest_results}")
    fi

    if ((${#files_to_edit[@]} == 0)); then
        echo "no extension files to edit"
    else
        edit "${files_to_edit[@]}"

        if $scss_found; then
            echo "running sasswatch"
            dir="$(dirname "${style_results}")/"
            sasswatch "${dir}style.scss"
        fi
    fi
}
alias ext="edit_extension_files"

conditional_d() {
    # Diff when 2 parameters are specified and they both are either files or directories.
    if [[ "${#}" -eq 2 ]] && [[ -e "${1}" ]] && [[ -e "${2}" ]]; then
        difference "${1}" "${2}"

    # Run version control diff when no parameters are specified.
    elif is_git; then
        rc_diff "$@"

    # Otherwise, run Docker.
    else
        docker "${@}"
    fi
}
alias d="conditional_d"

conditional_id() {
    # Show the version control diff as an inline (line) diff, never switching
    # to a word diff the way `d` does.
    if is_git; then
        rc_diff --inline "${@}"

    # Otherwise, run the shadowed `id`, so user lookups still work outside a repo.
    else
        command id "${@}"
    fi
}
alias id="conditional_id"

# Catch `id` typed transposed.
alias di="conditional_id"

generate_key() {
    read -p "authority (e.g. github, etc.)? " -r
    authority="${REPLY}"

    read -p "account (e.g. \"${USER}\", etc.)? " -r
    account="${REPLY}"

    keyfile="${HOME}/.ssh/id_rsa_${authority}_${account}"
    echo "authority: ${authority}"
    echo "account: ${account}"
    echo "keyfile: ${keyfile}"

    if [[ -f "${keyfile}" ]]; then
        echo "file exists: ${keyfile}"
        return 1
    fi

    response="$(display_confirm_prompt_info "Look good? [y/n]")"
    echo
    if ! [[ $response =~ ^[Yy]$ ]]; then
        echo "exiting"
        return
    fi

    set -x
    ssh-keygen -t "rsa" -b "4096" -f "${keyfile}" -C ""
    set +x
}

unlink() {
    for filename in "${@}"; do
        command unlink "${filename}"
    done
}

alias_cp() {
    file_name="${1}"

    # Call modified cp command to edit file name in place when only 1 parameter has been specified.
    if [[ "${#}" -eq 1 ]] && [[ -f "${file_name}" ]]; then
        # Usage:
        #   $ cp myfile.txt
        #   myfile (displayed)
        #   myfile2 (edited and return pressed)
        #   >>> cp myfile.txt myfile2.txt

        file_name_extension="$(basename "${file_name##*.}")"
        file_name_no_extension="${file_name%.*}"

        read -e -i "${file_name_no_extension}" "entered_file_name"

        # Attempt to copy the specified file to a unique name (race condition
        # possible, but not yet worth addressing).
        new_file_name="${entered_file_name}.${file_name_extension}"
        if [[ -f "${new_file_name}" ]]; then
            i=0
            while :; do
                ((i++))
                new_file_name="${entered_file_name}_${i}.${file_name_extension}"
                if ! [[ -f "${new_file_name}" ]]; then
                    echo "${new_file_name} (available)"
                    break
                else
                    echo "${new_file_name} (exists)"
                    sleep .1
                fi
            done
        fi

        if ! command cp "${file_name}" "${new_file_name}"; then
            diff --unified <(echo "${file_name}") <(echo -e "${file_name}\n${new_file_name}") | tail -n +4
        elif $COLORDIFF_INSTALLED; then
            #(
            #    $DIFF_SO_FANCY_INSTALLED &&
            #    diff --unified <(echo "${file_name}") <(echo -e "${file_name}\n${new_file_name}") | "diff-so-fancy" | tail -n +5
            #) ||
            diff --unified <(echo "${file_name}") <(echo -e "${file_name}\n${new_file_name}") | "colordiff" | tail -n +4
        else
            diff --unified <(echo "${file_name}") <(echo -e "${file_name}\n${new_file_name}") | tail -n +4
        fi

    # Call original cp command when any other number of parameters have been specified.
    else
        command cp "${@}"
    fi
}
alias cp="alias_cp"

response=""
read_with_initial_editable_input() {
    if [[ -n "${ZSH_VERSION}" ]]; then
        response="${1}"
        local prompt="${2}"
        vared -p "${prompt}" response
    elif [[ -n "${BASH_VERSION}" ]]; then
        inital_input="${1}"
        read -i "${inital_input}" -e "new_value"
        response="${new_value}"
    fi
}

alias_mv() {
    file_or_folder_name="${1}"

    file_is_git_tracked=false
    if [[ -f "${file_or_folder_name}" ]]; then
        git ls-files --error-unmatch "${file_or_folder_name}" &>/dev/null
        exit_code="${?}"
        if [[ "${exit_code}" -eq 1 ]]; then
            :
        elif [[ "${exit_code}" -eq 128 ]]; then
            :
        else
            file_is_git_tracked=true
        fi
    fi

    # Handle renaming git-tracked files.
    if $file_is_git_tracked; then

        read_with_initial_editable_input "${file_or_folder_name}" "Rename git file: "
        new_file_name="${response}"
        git mv "${file_or_folder_name}" "${new_file_name}" &&
            diff_strings_like_files "${file_or_folder_name}" "${new_file_name}"

    else

        # Call modified mv command to edit folder in place when only 1 parameter has
        # been specified and it's a folder.
        if [[ "${#}" -eq 1 ]] && [[ -d "${file_or_folder_name}" ]]; then
            read_with_initial_editable_input "${file_or_folder_name}" "Edit folder name: "
            new_folder_name="${response}"
            command mv "${file_or_folder_name}" "${new_folder_name}" &&
                diff_strings_like_files "${file_or_folder_name}" "${new_folder_name}"

        # Call modified mv command to edit file name in place when only 1 parameter
        # has been specified and it's a file.
        elif [[ "${#}" -eq 1 ]] && [[ -f "${file_or_folder_name}" ]]; then
            read_with_initial_editable_input "${file_or_folder_name}" "Edit file name: "
            new_file_name="${response}"
            command mv "${file_or_folder_name}" "${new_file_name}" &&
                diff_strings_like_files "${file_or_folder_name}" "${new_file_name}"

        # Display information when parameter is a file.
        elif [[ "${#}" -eq 1 ]] && [[ -f "${file_or_folder_name}" ]]; then
            command file "${@}"

        # Call original mv command when any other number of parameters have been specified.
        else
            command mv "${@}"
        fi

    fi
}
alias mv="alias_mv"

real_path() {
    # Display real path of the current directory when no parameters have been
    # specified.
    if [[ "${#}" -eq 0 ]]; then
        realpath .
    else
        realpath "${@}"
    fi
}
alias rp="real_path"

shell_double_quote() {
    # Wrap a string in double quotes, escaping the characters a shell still expands inside them.
    # Escape with sed; bash 3.2, bash 5 and zsh disagree on backslashes in ${var//}.
    local escaped
    escaped="$(printf "%s" "${1}" |
        sed 's/[\\"$`]/\\&/g')"
    printf '"%s"' "${escaped}"
}

realpath_copy_to_clipboard() {
    # Copy the real path to the clipboard and echo what was copied.
    # Double-quote each path so one with spaces pastes into a shell as a single word.
    # Leave the clipboard alone when any path is missing.
    local resolved_path
    if ! resolved_path="$(real_path "${@}")"; then
        return 1
    fi

    local single_path
    local quoted_paths=""

    while IFS= read -r single_path; do
        # Check existence here, since GNU realpath accepts a missing last component.
        if [[ ! -e "${single_path}" ]]; then
            echo "not copied, path does not exist: \"${single_path}\"" >&2
            return 1
        fi

        if [[ -n "${quoted_paths}" ]]; then
            quoted_paths+=$'\n'
        fi
        quoted_paths+="$(shell_double_quote "${single_path}")"
    done <<<"${resolved_path}"

    printf "%s" "${quoted_paths}" | c

    # Report to stderr so stdout stays clean when piped or redirected.
    echo "copied to clipboard:" >&2
    printf "%s\n" "${quoted_paths}" >&2
}
alias rpc="realpath_copy_to_clipboard"
alias rc="realpath_copy_to_clipboard"

alias_man() {
    # Print plain text when stdout is piped or redirected, since the caller
    # wants text to read rather than a browser tab.
    if [[ ! -t 1 ]]; then
        command man "${@}"

    # Hand flags and section numbers to the real man, since the html path
    # names its output after the first argument.
    elif [[ "${#}" -ne 1 ]]; then
        command man "${@}"
    elif [[ "${1}" == -* ]]; then
        command man "${@}"

    # Open man pages as html when on a Mac.
    elif [[ "${OSTYPE}" == "darwin"* ]]; then
        # Open man pages as html rather than a Preview pdf, whose minus signs
        # render as U+2212, so a search for "--verbose" finds nothing. Swap
        # "&minus;" for dashes with `sed`, since copying still yields it.
        man_file_path="$(\man --path "${1}" 2>/dev/null)"
        exit_code="${?}"
        if [[ "${exit_code}" -ne 0 ]]; then
            man_file_path="$(\man -w "${1}" 2>/dev/null)"
            exit_code="${?}"
            if [[ "${exit_code}" -ne 0 ]]; then
                echo "error. exit_code: ${exit_code}"
                return
            fi
        fi

        mkdir -p "${HOME}/man_html/"

        man_file_name="$(basename "${man_file_path}")"
        echo "file name: ${man_file_name}"

        if ! which groff &>/dev/null; then
            set -x
            brew install groff
            set +x
        fi

        # Write groff's table images beside the html, not into the cwd.
        if [[ "${man_file_name}" == *".gz" ]]; then
            gunzip --to-stdout "${man_file_path}" |
                groff -mandoc -T html -P -D"${HOME}/man_html" >"${HOME}/man_html/${1}.html"
        else
            groff -mandoc -T html -P -D"${HOME}/man_html" "${man_file_path}" >"${HOME}/man_html/${1}.html"
        fi

        sed -i "" $'s/&minus;/-/g' "${HOME}/man_html/${1}.html"

        open "${HOME}/man_html/${1}.html"

    # Open man pages regularly on all others.
    else
        command man "${@}"

        # TODO: Support opening man pages in pdf viewer on other systems.
        # Hint: f=$(mktemp); man -t "$@" > "$f" && ( {some-pdf-viewer} "$f" ; rm "$f" )
    fi
}
alias man="alias_man"

byobu_detach() {
    /usr/lib/byobu/include/tmux-detach-all-but-current-client
}
if [[ ! -z "${BYOBU_WINDOW_NAME}" ]]; then
    alias detach="byobu_detach"
fi

alias by="byobu"

alias k="kill"
alias ka="killall"

# Force colored pre-commit output.
# Without this, pre-commit defaults to plain text on `git commit`.
export PRE_COMMIT_COLOR=always

alias pc="pre-commit"
alias pca="pre-commit run --all-files --show-diff-on-failure"

# Override `type` to fuzzy-pick a defined function when run bare. Interactive-only:
# the bare-arg path shells out to fzf, and non-interactive shells (Claude Code's
# Bash tool, scripts, CI) inherit the alias but not this function, so type would break.
if [[ $- == *i* ]]; then
    _type() {
        # Display a list of the currently defined bash functions when the `type'
        # command is run without any parameters.
        if [[ "${#}" -eq 0 ]]; then
            result=$(
                set |
                    \grep -E "^_?[a-z][a-z_]+ \()" |
                    awk '{ print $1 }' |
                    fzf \
                        --exit-0 \
                        --info="hidden" \
                        --preview-window="right:70%" \
                        --preview='source ~/.dot-star/bootstrap/.bash_profile; type {}' \
                        --select-1
            )
            return_code="${?}"

            # Stop edit when canceled.
            # "130 Interrupted with CTRL-C or ESC"
            if [[ "${return_code}" -eq 130 ]]; then
                return
            fi

            builtin type "${result}"

        # Run regular `type' command.
        else
            builtin type "$@"
        fi
    }
    alias type="_type"
fi

go_to_root() {
    # Walk up to the nearest `.git`, or `/` if none. A worktree root has a `.git` file, the main checkout a dir.
    while :; do
        if [[ -e ".git" ]]; then
            l
            break
        elif [[ "${PWD}" == "/" ]]; then
            break
        else
            cd ..
        fi
    done
}

conditional_r() {
    # Go to the repo root when bare, else copy each file's real path as `rc` does:
    #   r            # cd to the nearest `.git`
    #   r foo.sh     # copy "/abs/path/to/foo.sh"
    if [[ "${#}" -eq 0 ]]; then
        go_to_root
    else
        realpath_copy_to_clipboard "${@}"
    fi
}
alias r="conditional_r"
alias rv="go_to_root && v."

go_to_main_checkout() {
    # Walk up to the main checkout (a `.git` directory), skipping worktree roots (a `.git` file). `r` stops at the worktree; `rr` goes past it.
    while :; do
        if [[ -d ".git" ]]; then
            l
            break
        elif [[ "${PWD}" == "/" ]]; then
            break
        else
            cd ..
        fi
    done
}
alias rr="go_to_main_checkout"

git_worktree_cd() {
    # cd into a git worktree, mirroring the cwd's path within the current
    # worktree into the target worktree when that subdirectory exists.
    # Without args, fzf-pick from `git worktree list'. With a positive integer,
    # jump straight to that row of the recency-sorted listing shown by `s`.
    # Usage:
    #   $ wt
    #   $ wt 3
    #   $ wt pattern

    if ! git rev-parse --is-inside-work-tree &>/dev/null; then
        echo "not in a git repository"
        return 1
    fi

    # Prepend a 1-based index to `git_worktree_list_sorted`'s output so the
    # row numbers match `s`'s listing. Columns:
    #   idx \t mtime \t entry \t sha \t branch_kept \t name \t rel.
    local indexed_list
    indexed_list="$(git_worktree_list_sorted | awk -F'\t' '{print NR"\t"$0}')"
    if [[ -z "${indexed_list}" ]]; then
        echo "no linked worktrees"
        return 1
    fi

    local worktree_path

    # Numeric arg: jump directly to row N of the sorted list.
    if [[ "${#}" -eq 1 && "${1}" =~ ^[0-9]+$ ]]; then
        worktree_path="$(echo "${indexed_list}" | awk -F'\t' -v n="${1}" '$1 == n { print $3; exit }')"
        if [[ -z "${worktree_path}" ]]; then
            echo "no worktree at index ${1}"
            return 1
        fi
    else
        local source_list
        if [[ "${#}" -eq 0 ]]; then
            source_list="${indexed_list}"
        else
            source_list="$(echo "${indexed_list}" | \grep --ignore-case -- "${1}")"
            if [[ -z "${source_list}" ]]; then
                echo "no worktree matching \"${1}\""
                return 1
            fi
        fi

        # Index width comes from the unfiltered list so digits stay aligned even
        # after a grep filter trims the visible rows.
        local total_count
        local num_width
        total_count="$(echo "${indexed_list}" | wc -l | tr -d ' ')"
        num_width="${#total_count}"

        # Build TSV: the path hidden in column 1, a colored display after; fzf
        # returns the whole line. Compute max_name in awk, since bash's `read`
        # collapses consecutive tabs and would eat the empty branch_kept column.
        local display_list
        display_list="$(
            echo "${source_list}" |
                awk -F'\t' -v num_width="${num_width}" "$(relative_age_color_awk)"'
                    {
                        lines[NR] = $0
                        if (length($6) > max_name) {
                            max_name = length($6)
                        }
                    }
                    END {
                        total = NR
                        for (i = 1; i <= total; i++) {
                            split(lines[i], f, "\t")
                            idx = f[1]; entry = f[3]; sha = f[4]; branch_kept = f[5]; name = f[6]; rel = f[7]
                            if (total <= 1) {
                                code = 255
                            } else {
                                code = 255 - int((i - 1) * 16 / (total - 1))
                            }
                            # Fall back to the rank fade for an age too old to
                            # carry a recency tint of its own.
                            color = age_color(rel)
                            if (color == "") {
                                color = sprintf("\033[38;5;%dm", code)
                            }
                            idx_str = sprintf("%*d", num_width, idx)
                            if (branch_kept == "") {
                                printf "%s\t\033[2m%s\033[0m  \033[38;5;80m%-*s\033[0m  \033[33m%s\033[0m %s(%s)\033[0m\n", entry, idx_str, max_name, name, sha, color, rel
                            } else {
                                printf "%s\t\033[2m%s\033[0m  \033[38;5;80m%-*s\033[0m  \033[33m%s\033[0m %s(%s)\033[0m  \033[38;5;177m%s\033[0m\n", entry, idx_str, max_name, name, sha, color, rel, branch_kept
                            }
                        }
                    }
                '
        )"

        # Preview the highlighted worktree's status and `d`-style diff, staged
        # first. `truncate_long` clips minified lines so `:wrap` stays usable;
        # the trailing reset closes a color cut mid-line.
        local preview_cmd='
            if ! cd {1}; then
                exit
            fi
            truncate_long() {
                awk '\''{ if (length > 500) print substr($0,1,500) "…\033[0m"; else print }'\''
            }
            git -c color.status=always status --untracked-files=all | truncate_long
            echo
            if [[ -n "$(git diff --cached 2>/dev/null)" ]]; then
                git diff --cached --color=always | truncate_long
            else
                git diff --color=always | truncate_long
            fi
        '

        local selected
        selected="$(
            echo "${display_list}" |
                fzf \
                    --ansi \
                    --delimiter=$'\t' \
                    --with-nth=2.. \
                    --exit-0 \
                    --info="hidden" \
                    --select-1 \
                    --preview="${preview_cmd}" \
                    --preview-window="down:75%:wrap"
        )"
        local return_code="${?}"

        # "130 Interrupted with CTRL-C or ESC"
        if [[ "${return_code}" -eq 130 ]]; then
            return
        fi

        if [[ -z "${selected}" ]]; then
            return
        fi

        worktree_path="${selected%%$'\t'*}"
    fi

    # Path of cwd relative to the current worktree's top-level.
    local current_toplevel
    current_toplevel="$(git rev-parse --show-toplevel)"
    local relative_path="${PWD#"${current_toplevel}"}"
    relative_path="${relative_path#/}"

    local target_path="${worktree_path}"
    if [[ -n "${relative_path}" ]]; then
        target_path="${worktree_path}/${relative_path}"

        # Fall back to the deepest existing ancestor when the mirrored
        # subdirectory doesn't exist in the target worktree.
        while [[ ! -d "${target_path}" && "${target_path}" != "${worktree_path}" ]]; do
            target_path="$(dirname -- "${target_path}")"
        done
    fi

    cd "${target_path}"
}
alias wt="git_worktree_cd"

git_worktree_list_all() {
    # List every linked worktree, newest last, in the table `s` shows. Unlike
    # `s`, run from any worktree and print every row rather than the first 10.
    # Usage:
    #   $ wta

    if ! git rev-parse --is-inside-work-tree &>/dev/null; then
        echo "not in a git repository"
        return 1
    fi

    local sorted_worktrees
    sorted_worktrees="$(git_worktree_list_sorted)"
    if [[ -z "${sorted_worktrees}" ]]; then
        echo "no linked worktrees"
        return 1
    fi

    # Rebind digit aliases `1`..`N` to `cd <worktree-path>`, as `s` does, even
    # when `s` already bound them: rows rank by recency, so a stale binding can
    # name another worktree.
    local idx=1
    local entry
    while read -r entry; do
        alias -- "${idx}"="cd ${entry}"
        idx=$((idx + 1))
    done < <(echo "${sorted_worktrees}" | awk -F'\t' '{print $2}')

    echo "${sorted_worktrees}" |
        git_worktree_list_render 0
}
alias wta="git_worktree_list_all"

git_worktree_done() {
    # Merge the current worktree's branch into the default branch in
    # the main checkout, remove the worktree, and delete the branch.
    # Local only; no push.
    # Usage:
    #   $ wtd

    if ! git rev-parse --is-inside-work-tree &>/dev/null; then
        echo "not in a git repository"
        return 1
    fi

    local worktree_path
    worktree_path="$(git rev-parse --show-toplevel)"

    # Refuse to run from the main checkout.
    if [[ "${worktree_path}" != *"/worktrees/"* ]]; then
        echo "not inside a worktree under a worktrees/ directory"
        return 1
    fi

    local branch
    branch="$(git symbolic-ref --quiet --short HEAD)"
    if [[ -z "${branch}" ]]; then
        echo "worktree HEAD is detached"
        return 1
    fi

    # Refuse if the worktree has uncommitted or untracked changes, since wtd
    # deletes it; ignore an untracked .claude/settings.local.json, the runtime
    # permissions file. List untracked files individually, so the carve-out
    # still matches when .claude/ is wholly untracked.
    local dirty
    dirty="$(git status --porcelain --untracked-files=all | grep --invert-match '^?? \.claude/settings\.local\.json$' || true)"
    if [[ -n "${dirty}" ]]; then
        echo "worktree has uncommitted changes"
        return 1
    fi

    # Main checkout is always the first entry in `git worktree list'.
    local main_checkout
    main_checkout="$(git worktree list | awk 'NR==1 {print $1}')"
    if [[ -z "${main_checkout}" || ! -d "${main_checkout}" ]]; then
        echo "could not locate main checkout"
        return 1
    fi

    local default_branch
    if ! default_branch="$(git_default_branch "${main_checkout}")"; then
        echo "could not determine default branch in \"${main_checkout}\""
        return 1
    fi

    # Path of cwd relative to the worktree top, so we can land in the
    # equivalent directory inside the main checkout.
    local relative_path="${PWD#"${worktree_path}"}"
    relative_path="${relative_path#/}"

    cd "${main_checkout}" || return 1

    # Swallow "Already on 'master'" / "Switched to branch" chatter on success;
    # surface the captured output only when the checkout actually fails.
    local checkout_output
    if ! checkout_output="$(git checkout "${default_branch}" 2>&1)"; then
        echo "${checkout_output}"
        echo "failed to checkout ${default_branch}"
        return 1
    fi

    # Retry the fast-forward after stashing unrelated dirty files in the main
    # checkout. Pop the stash after `git worktree remove`, so a pop conflict
    # meets a tidy state.
    local stashed=0
    local ff_output
    local ff_status
    ff_output="$(git merge --ff-only "${branch}" 2>&1)"
    ff_status="${?}"

    if [[ "${ff_status}" -ne 0 && "${ff_output}" == *"would be overwritten by merge"* ]]; then
        echo "${ff_output}"
        echo "main checkout has unrelated dirty files; stashing before FF"

        # Stash untracked files too: an untracked file at a path the branch
        # adds blocks the FF the same way a tracked edit does.
        if ! git stash push \
            --include-untracked \
            --message "worktree-done auto-stash before FF"; then
            echo "failed to stash unrelated changes in main checkout"
            return 1
        fi
        stashed=1
        ff_output="$(git merge --ff-only "${branch}" 2>&1)"
        ff_status="${?}"
    fi

    local ff_failure=""
    if [[ "${ff_status}" -ne 0 ]]; then
        echo "branch \"${branch}\" has diverged from ${default_branch}; rebasing onto ${default_branch}"
        if ! git -C "${worktree_path}" rebase "${default_branch}"; then
            ff_failure="rebase of \"${branch}\" onto branch ${default_branch} failed"
        elif ! git merge --ff-only "${branch}"; then
            ff_failure="fast-forward merge of \"${branch}\" into branch ${default_branch} failed after rebase"
        fi
    fi

    # Restore the auto-stash before bailing, so a failed FF doesn't strand the
    # main checkout's edits on the stash stack.
    if [[ -n "${ff_failure}" ]]; then
        if [[ "${stashed}" -eq 1 ]] && ! git stash pop; then
            echo "failed to pop the auto-stash; resolve manually with \"git stash pop\""
        fi
        echo "${ff_failure}"
        return 1
    fi

    if ! git worktree remove "${worktree_path}"; then
        echo "failed to remove worktree at \"${worktree_path}\""
        return 1
    elif ! git branch --delete "${branch}"; then
        echo "failed to delete branch \"${branch}\""
        return 1
    fi

    if [[ "${stashed}" -eq 1 ]]; then
        if ! git stash pop; then
            echo "failed to pop the auto-stash; resolve manually with \"git stash pop\""
            return 1
        fi
    fi

    # Record the landed repo for claude_run's unpushed-commit check on exit,
    # since a land moves commits without a `git commit` its hook would catch.
    if [[ -n "${CLAUDE_RUN_COMMITTED_REPOS:-}" ]]; then
        echo "${main_checkout}" >>"${CLAUDE_RUN_COMMITTED_REPOS}"
    fi

    # Mirror the worktree's relative subdirectory in the main checkout
    # when it exists; otherwise stay at the top level.
    local target_path="${main_checkout}"
    if [[ -n "${relative_path}" && -d "${main_checkout}/${relative_path}" ]]; then
        target_path="${main_checkout}/${relative_path}"
    fi
    cd "${target_path}"
}
alias wtd="git_worktree_done"
alias wtdone="git_worktree_done"

git_worktree_promote() {
    # Fast-forward the default branch in the main checkout to the current
    # worktree's branch tip, keeping the worktree and branch in place so
    # you can keep committing. Like wtd minus the teardown. Local only; no push.
    # Usage:
    #   $ promote

    if ! git rev-parse --is-inside-work-tree &>/dev/null; then
        echo "not in a git repository"
        return 1
    fi

    local worktree_path
    worktree_path="$(git rev-parse --show-toplevel)"

    # Refuse to run from the main checkout.
    if [[ "${worktree_path}" != *"/worktrees/"* ]]; then
        echo "not inside a worktree under a worktrees/ directory"
        return 1
    fi

    local branch
    branch="$(git symbolic-ref --quiet --short HEAD)"
    if [[ -z "${branch}" ]]; then
        echo "worktree HEAD is detached"
        return 1
    fi

    # Capture whether tracked files are dirty without gating: a plain
    # fast-forward promotes only commits. Gate on it only on the rebase path.
    # Leave untracked files to rebase's own overwrite check.
    local dirty
    dirty="$(git status --porcelain | grep --invert-match '^?? ' || true)"

    # Main checkout is always the first entry in `git worktree list'.
    local main_checkout
    main_checkout="$(git worktree list | awk 'NR==1 {print $1}')"
    if [[ -z "${main_checkout}" || ! -d "${main_checkout}" ]]; then
        echo "could not locate main checkout"
        return 1
    fi

    local default_branch
    if ! default_branch="$(git_default_branch "${main_checkout}")"; then
        echo "could not determine default branch in \"${main_checkout}\""
        return 1
    fi

    # Gate a dirty worktree only when a rebase is unavoidable: a diverged branch
    # must rebase before it can fast-forward, and rebase refuses a dirty tree.
    if ! git merge-base --is-ancestor "${default_branch}" HEAD; then
        if [[ -n "${dirty}" ]]; then
            echo "branch \"${branch}\" has diverged from ${default_branch} and needs a rebase, but the worktree has uncommitted changes; commit or stash them first"
            return 1
        fi
    fi

    # Return here when done; promote keeps the worktree, so we stay put.
    local original_pwd="${PWD}"

    cd "${main_checkout}" || return 1

    # Swallow "Already on 'master'" / "Switched to branch" chatter on success;
    # surface the captured output only when the checkout actually fails.
    local checkout_output
    if ! checkout_output="$(git checkout "${default_branch}" 2>&1)"; then
        echo "${checkout_output}"
        echo "failed to checkout ${default_branch}"
        return 1
    fi

    # Remember the pre-promote tip so we can report the fast-forward range.
    local old_tip
    old_tip="$(git rev-parse --short HEAD)"

    # Try the FF; if it's blocked by unrelated dirty files in the main checkout,
    # stash them and retry, then pop once the FF lands.
    local stashed=0
    local ff_output
    local ff_status
    ff_output="$(git merge --ff-only "${branch}" 2>&1)"
    ff_status="${?}"

    if [[ "${ff_status}" -ne 0 && "${ff_output}" == *"would be overwritten by merge"* ]]; then
        echo "${ff_output}"
        echo "main checkout has unrelated dirty files; stashing before FF"

        # Stash untracked files too: an untracked file at a path the branch
        # adds blocks the FF the same way a tracked edit does.
        if ! git stash push \
            --include-untracked \
            --message "worktree-promote auto-stash before FF"; then
            echo "failed to stash unrelated changes in main checkout"
            return 1
        fi
        stashed=1
        ff_output="$(git merge --ff-only "${branch}" 2>&1)"
        ff_status="${?}"
    fi

    # Hold a failure until the auto-stash is popped, so a failed FF doesn't
    # strand the main checkout's edits on the stash stack.
    local ff_failure=""
    if [[ "${ff_status}" -ne 0 ]]; then
        echo "branch \"${branch}\" has diverged from ${default_branch}; rebasing onto ${default_branch}"
        if ! git -C "${worktree_path}" rebase "${default_branch}"; then
            ff_failure="rebase of \"${branch}\" onto branch ${default_branch} failed"
        elif ! git merge --ff-only "${branch}"; then
            ff_failure="fast-forward merge of \"${branch}\" into branch ${default_branch} failed after rebase"
        fi
    fi

    if [[ "${stashed}" -eq 1 ]]; then
        if ! git stash pop; then
            echo "failed to pop the auto-stash; resolve manually with \"git stash pop\""
            return 1
        fi
    fi

    if [[ -n "${ff_failure}" ]]; then
        echo "${ff_failure}"
        return 1
    fi

    local new_tip
    new_tip="$(git rev-parse --short HEAD)"
    echo "✅ Promoted \"${branch}\" onto ${default_branch} (fast-forwarded ${old_tip}..${new_tip})"

    # Record the promoted repo for claude_run's unpushed-commit check on exit,
    # since a promote moves commits without a `git commit` its hook would catch.
    if [[ -n "${CLAUDE_RUN_COMMITTED_REPOS:-}" ]]; then
        echo "${main_checkout}" >>"${CLAUDE_RUN_COMMITTED_REPOS}"
    fi

    # Promote keeps the worktree and branch; return to where we started.
    cd "${original_pwd}"
}
alias pro="git_worktree_promote"
alias promote="git_worktree_promote"

git_worktree_prune() {
    # Prune git's stale worktree metadata, then remove any linked
    # worktree whose branch is fully merged into the default branch
    # and whose tree is clean. Skip and report on anything dirty,
    # detached, or unmerged.
    # Usage:
    #   $ wtp

    if ! git rev-parse --is-inside-work-tree &>/dev/null; then
        echo "not in a git repository"
        return 1
    fi

    git worktree prune

    local main_checkout
    main_checkout="$(git worktree list | awk 'NR==1 {print $1}')"
    if [[ -z "${main_checkout}" || ! -d "${main_checkout}" ]]; then
        echo "could not locate main checkout"
        return 1
    fi

    local default_branch
    if ! default_branch="$(git_default_branch "${main_checkout}")"; then
        echo "could not determine default branch in \"${main_checkout}\""
        return 1
    fi

    local worktree_path=""
    local branch=""
    local detached=0
    local line
    while IFS= read -r line || [[ -n "${line}" ]]; do
        if [[ -z "${line}" ]]; then
            git_worktree_prune_one "${main_checkout}" "${worktree_path}" "${branch}" "${detached}" "${default_branch}"
            worktree_path=""
            branch=""
            detached=0
        elif [[ "${line}" == "worktree "* ]]; then
            worktree_path="${line#worktree }"
        elif [[ "${line}" == "branch "* ]]; then
            branch="${line#branch refs/heads/}"
        elif [[ "${line}" == "detached" ]]; then
            detached=1
        fi
    done < <(git worktree list --porcelain)
    git_worktree_prune_one "${main_checkout}" "${worktree_path}" "${branch}" "${detached}" "${default_branch}"
}

git_worktree_prune_one() {
    # Per-worktree helper for git_worktree_prune. Removes the linked
    # worktree at ${2} and deletes its branch ${3} (in main checkout
    # ${1}) iff the tree is clean, HEAD is on a branch, and the branch
    # is fully merged into ${5}. Echoes a skip reason otherwise.
    # Args:
    #   1: main_checkout    path of the main checkout
    #   2: worktree_path    path of the linked worktree to consider
    #   3: branch           short branch name, or empty if detached
    #   4: detached         1 if HEAD is detached, 0 otherwise
    #   5: default_branch   branch to compare against (e.g. main / master)

    local main_checkout="${1}"
    local worktree_path="${2}"
    local branch="${3}"
    local detached="${4}"
    local default_branch="${5}"

    if [[ -z "${worktree_path}" ]]; then
        return
    elif [[ "${worktree_path}" == "${main_checkout}" ]]; then
        return
    elif ((detached)); then
        echo "skip worktree \"${worktree_path}\": detached HEAD"
        return
    elif [[ -z "${branch}" ]]; then
        echo "skip worktree \"${worktree_path}\": no branch"
        return
    elif [[ -n "$(git -C "${worktree_path}" status --porcelain 2>/dev/null)" ]]; then
        echo "skip worktree \"${worktree_path}\": uncommitted changes"
        return
    elif ! branch_is_absorbed "${main_checkout}" "${branch}" "${default_branch}"; then
        echo "skip worktree \"${worktree_path}\": branch \"${branch}\" not merged into ${default_branch}"
        return
    elif ! git -C "${main_checkout}" worktree remove "${worktree_path}"; then
        echo "failed to remove worktree at \"${worktree_path}\""
        return
    # Force the delete, since git's own check refuses a branch that landed under new hashes.
    elif ! git -C "${main_checkout}" branch \
        --delete \
        --force \
        "${branch}"; then
        echo "failed to delete branch \"${branch}\""
        return
    fi

    echo "removed \"${worktree_path}\" (branch \"${branch}\")"
}

branch_is_absorbed() {
    # Returns 0 iff <branch> contributes nothing new to <default_branch>:
    # branch is an ancestor of default_branch (fast-forward / merge
    # commit), each of its commits has a copy there (rebase /
    # cherry-pick), or merging branch into default_branch would yield
    # default_branch's existing tree (squash).
    # Args:
    #   1: main_checkout    path of the main checkout
    #   2: branch           short branch name to test
    #   3: default_branch   branch to compare against (e.g. main / master)

    local main_checkout="${1}"
    local branch="${2}"
    local default_branch="${3}"

    # Accept branches whose tip is already in default_branch's history.
    if git -C "${main_checkout}" merge-base --is-ancestor "${branch}" "${default_branch}" &>/dev/null; then
        return 0
    # Accept branches whose every commit was copied over, even when later edits make a merge conflict.
    elif branch_commits_are_copied "${main_checkout}" "${branch}" "${default_branch}"; then
        return 0
    fi

    local merged_tree

    # Compute the tree that merging branch into default_branch would produce.
    if ! merged_tree="$(git -C "${main_checkout}" merge-tree --write-tree "${default_branch}" "${branch}" 2>/dev/null)"; then
        return 1
    fi

    local default_tree

    # Resolve default_branch's current tree for comparison.
    if ! default_tree="$(git -C "${main_checkout}" rev-parse "${default_branch}^{tree}" 2>/dev/null)"; then
        return 1
    fi

    # Treat equal trees as evidence that the branch added nothing new to default_branch.
    [[ -n "${merged_tree}" && "${merged_tree}" == "${default_tree}" ]]
}

branch_commits_are_copied() {
    # Returns 0 iff every commit <branch> has beyond <default_branch>
    # has a copy there: the same patch under another hash.
    # Args:
    #   1: main_checkout    path of the main checkout
    #   2: branch           short branch name to test
    #   3: default_branch   branch to compare against (e.g. main / master)

    local main_checkout="${1}"
    local branch="${2}"
    local default_branch="${3}"
    local merge_commits

    # Reject branches holding a merge commit, which can carry edits no patch below shows.
    if ! merge_commits="$(git -C "${main_checkout}" rev-list --merges "${default_branch}..${branch}" 2>/dev/null)"; then
        return 1
    elif [[ -n "${merge_commits}" ]]; then
        return 1
    fi

    local branch_patch_ids
    branch_patch_ids="$(git_patch_ids "${main_checkout}" "${default_branch}..${branch}")"
    if [[ -z "${branch_patch_ids}" ]]; then
        return 1
    fi

    local default_patch_ids
    default_patch_ids="$(git_patch_ids "${main_checkout}" "${branch}..${default_branch}")"

    local patch_id
    while IFS= read -r patch_id; do
        if [[ $'\n'"${default_patch_ids}"$'\n' != *$'\n'"${patch_id}"$'\n'* ]]; then
            return 1
        fi
    done <<<"${branch_patch_ids}"
}

git_patch_ids() {
    # Print a patch id per non-merge commit in a range, equal for commits
    # that make the same change.
    # Args:
    #   1: main_checkout    path of the main checkout
    #   2: range            commits to read (e.g. master..topic)

    local main_checkout="${1}"
    local range="${2}"

    # Compare whitespace and binary contents too, which `git cherry` and a plain diff leave out.
    git -C "${main_checkout}" rev-list --no-merges "${range}" |
        git -C "${main_checkout}" diff-tree \
            --binary \
            --no-ext-diff \
            --no-textconv \
            --patch \
            --stdin |
        git patch-id --verbatim |
        cut -d " " -f 1
}

git_default_branch() {
    # Print the repository's default branch name. Tries origin/HEAD
    # first, then falls back to a local "main" or "master" branch.
    # Returns 1 with empty output if none can be determined.
    # Args:
    #   1: main_checkout    path of the main checkout

    local main_checkout="${1}"

    local symbolic_ref
    if symbolic_ref="$(git -C "${main_checkout}" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null)"; then
        echo "${symbolic_ref#origin/}"
    elif git -C "${main_checkout}" show-ref --verify --quiet refs/heads/main; then
        echo "main"
    elif git -C "${main_checkout}" show-ref --verify --quiet refs/heads/master; then
        echo "master"
    else
        return 1
    fi
}
alias wtp="git_worktree_prune"

function wget {
    set -x
    curl --remote-name --user-agent "" "${@}"
    set +x
}

alias wget="wget"
alias wg="wget"

conditional_w() {
    if git rev-parse --is-inside-work-tree &>/dev/null; then
        # In a git repo: behave like `wt` (worktree picker / switcher).
        git_worktree_cd "${@}"
    elif [[ "${#}" -eq 0 ]]; then
        # Outside a repo, no args: list who's logged in.
        command w
    else
        # Outside a repo, with args: download via wget.
        wget "${@}"
    fi
}
alias w="conditional_w"

alias wh="which"

outdated() {
    # TODO: Run both `npm outdated' and `brew outdated'.
    npm outdated
}
alias outdated="outdated"

alias_repeat() {
    command_with_args_to_repeatedly_do="${@}"

    sequence=0
    while :; do
        # Recalculate cols each iteration as screen may have been resized.
        cols="$(tput cols)"
        echo
        printf -- '#%.0s' $(seq 1 $cols)
        echo
        echo "seq ${sequence} running \`$command_with_args_to_repeatedly_do'"
        $command_with_args_to_repeatedly_do

        ((sequence += 1))
        sleep 1
    done
}
alias repeat="alias_repeat"

repeat_wd() {
    # Watch directory, run command (or alias!), repeat.
    #
    # $ wdrepeat yarn lint
    # >> while :; do watch_dir; yarn lint; done
    #
    # $ repeatwd 'clear; pyenv activate myenv; python -m pytest -rP some_test.py -k "somekeyword"'
    # >> while :; do watch_dir; clear; pyenv activate myenv; python -m pytest -rP some_test.py -k "somekeyword"; done

    command_with_args_to_repeatedly_do="${@}"

    # echo "command_with_args_to_repeatedly_do: \"${command_with_args_to_repeatedly_do}\""

    screen_name="repeat_command_${RANDOM}"

    # Start screen in "detached" mode with a session name.
    screen -S "${screen_name}" -t "master" -d -m

    # Wait for screen to be ready before opening new sessions.
    sleep 1

    # Create a new tab and send a command to it.
    # TODO: Display command being run and horizontal rule between each execution as in alias_repeat().
    screen -S "${screen_name}" -X "screen" -t "my_screen_1"
    screen -S "${screen_name}" -p "my_screen_1" -X stuff "while :; do watch_dir; ${command_with_args_to_repeatedly_do}; done"$'\n'

    # Exit the first screen.
    screen -S "${screen_name}" -p "0" -X stuff $'exit\n'

    # Attach.
    screen -r "${screen_name}"
}
alias repeatwd="repeat_wd"
alias wdrepeat="repeat_wd"

alias md="mkdir"

alias dsstore="find . -name \".DS_Store\" -type f -print -delete"

zip_clean() {
    archive_path="${1}"

    before="$(unzip -l "${archive_path}")"

    zip --delete "${archive_path}" "__MACOSX/*" "*/.DS_Store"

    after="$(unzip -l "${archive_path}")"

    diff_strings_like_files "${before}" "${after}"
}
alias zip_clean="zip_clean"

python_check_syntax() {
    filename="${1}"
    python3 -m py_compile "${filename}"
}
alias python_check_syntax="python_check_syntax"

brew_update() {
    brew update
    brew upgrade
    brew cleanup
}
alias bu="brew_update"

curl_example() {
    set -x
    curl \
        --include \
        --user-agent "" \
        "http://www.example.com/" |
        head --lines=20
    set +x
}
alias ce="curl_example"

curl_neverssl() {
    set -x
    curl \
        --include \
        --user-agent "" \
        "http://www.neverssl.com/" |
        head --lines=20
    set +x
}
alias cn="curl_neverssl"

# Ping over IPv6 when it reaches the host. A phone hotspot on an IPv6-only carrier can
# stop forwarding IPv4 while IPv6 keeps working.
alive() {
    local host="google.com"

    while :; do
        if ping6 -c 1 "${host}" >/dev/null 2>&1; then
            ping6 "${host}"
        else
            ping "${host}"
        fi

        date
        sleep 1
        echo
    done
}
alias al="alive"

conditional_a() {
    # Handle a -> `alive'.
    if [[ $# -eq 0 ]]; then
        alive

    # Handle a -> `git add'.
    else
        git add "$@"
    fi
}

alias a="conditional_a"

# Attempt to install pipdeptree as pip-sync or similar may have uninstalled it.
alias pipdeptree="pip install pipdeptree; pipdeptree"

conditional_hs() {
    if [[ ${#} -eq 0 ]]; then
        cd ~/.hammerspoon/ && l
    else
        command hs "$@"
    fi
}
alias .hs="conditional_hs"
alias hs="conditional_hs"

remove_pycache_directories() {
    # Remove pycache directories.
    find . -type d -name "__pycache__" |
        xargs -L 1 rm -rf
}
alias pyc="remove_pycache_directories"

remove_empty_directories() {
    # Remove pycache directories that can cause rmdir command to fail.
    remove_pycache_directories

    # Attempt to remove empty directories. Using rmdir which errors when the
    # directory is not empty as we only want to remove empty directories.
    find . \
        -type d \
        -empty \
        \( \
        -path "*/.*" -prune -o \
        -path "*/.git" -prune -o \
        -print \
        \) |
        xargs -L 1 -I {} sh -c 'echo "Removing directory: {}"; rmdir "{}"'
}

alias rm_empty_dir="remove_empty_directories"
alias rmdir_empty="remove_empty_directories"

alias_calendar() {
    # Allow passing arbitrary dates to calendar.
    #
    # before:
    #   $ calendar jul2025
    #   usage: calendar [-A days] [-a] [-B days] [-D sun|moon] [-d]
    #                   [-F friday] [-f calendarfile] [-l longitude]
    #                   [-t dd[.mm[.year]]] [-U utcoffset] [-W days]
    #
    # after:
    #   $ cal jul2025
    #        July 2025
    #   Su Mo Tu We Th Fr Sa
    #          1  2  3  4  5
    #    6  7  8  9 10 11 12
    #   13 14 15 16 17 18 19
    #   20 21 22 23 24 25 26
    #   27 28 29 30 31

    require_jq

    user_date="${@}"

    # echo "user date: ${user_date}"

    if [[ -z "${user_date}" ]]; then
        user_date="$(date +"%Y-%m-%d")"

        # echo "user date: ${user_date}"
    fi

    # echo "user date: ${user_date}"
    # echo

    code="$(
        cat <<\EOF
$user_input_arg_1 = 'first day of ' . $argv['1'];

$timezone = 'America/Los_Angeles';
$timezone = 'America/New_York';
date_default_timezone_set($timezone);

$datetime = new DateTime($user_input_arg_1);
echo json_encode(array(
    'month' => $datetime->format('m'),
    'year' => $datetime->format('Y'),
));
EOF
    )"
    result="$(php -r "${code}" "${user_date}")"

    # echo "result: ${result}"

    month="$(echo "${result}" | \jq --raw-output ".month")"

    # echo "month: ${month}"

    year="$(echo "${result}" | \jq --raw-output ".year")"

    # echo "year: ${year}"

    /usr/bin/cal -m "${month}" "${year}"
}
alias cal="alias_calendar"

open_files() {
    results="${1}"
    result_count=$(echo "${results}" | count_lines)

    if [[ $result_count -eq 0 ]]; then
        echo "no files to open"
        return
    elif [[ $result_count -gt 10 ]]; then
        response="$(display_confirm_prompt_caution "Are you sure you want to open ${result_count} files? [y/n]")"
        echo
        if ! [[ $response =~ ^[Yy]$ ]]; then
            return
        fi
    fi

    # Convert result lines to array.
    files_array=()
    while IFS= read -r line; do
        files_array+=("${line}")
    done <<<"${results}"

    # Open results as a list of file path arguments.
    # Pass an expanded array containing the list of file paths to the edit
    # command using the at sign:
    #   $ edit "${files_array[@]}"
    # instead of just using:
    #   $ edit "${files_array}"
    edit "${files_array[@]}"
}
