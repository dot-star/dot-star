require_docker() {
    if [[ "${OSTYPE}" == "darwin"* ]]; then
        if [[ ! -d "/Applications/Docker.app" ]]; then
            echo -e '\x1b[0;93mWARNING\x1b[0m: docker required'

            set -x
            brew install docker --cask
            set +x
        fi
    fi
}

docker_psa() {
    clear

    ps_result=$(docker ps --all --format "table {{.Image}}\t{{.Names}}\t{{.Ports}}\t{{.Status}}")
    ps_table_header=$(echo "${ps_result}" | head --lines=1)
    ps_table_rows_up=$(
        echo "${ps_result}" |
            tail --lines=+2 |
            \grep "Up" |
            # List running instances first.
            sort --ignore-leading-blanks --version-sort --key=4 --key=2 --key=1
    )
    ps_table_rows_exited=$(
        echo "${ps_result}" |
            tail --lines=+2 |
            \grep "Exited" |
            # List running instances first.
            sort --ignore-leading-blanks --version-sort --key=4 --key=2 --key=1
    )

    i=0
    echo "${ps_table_header}"
    echo "${ps_table_rows_up}" | while read row; do
        if [ $(($i % 2)) -eq 0 ]; then
            echo -e "\e[48;5;235m${row}\e[0m"
        else
            echo -e "\e[48;5;232m${row}\e[0m"
        fi
        ((i += 1))
    done
    echo "${ps_table_rows_exited}" | while read row; do
        echo -e "\e[2;40;97m${row}\e[0m"
        ((i += 1))
    done
    echo

    images_result="$(docker images)"
    images_table_header=$(echo "${images_result}" | head --lines=1)
    images_table_rows=$(
        echo "${images_result}" |
            tail --lines=+2
    )
    echo "${images_table_header}"
    echo "${images_table_rows}" | while read row; do
        if [ $(($i % 2)) -eq 0 ]; then
            echo -e "\e[48;5;235m${row}\e[0m"
        else
            echo -e "\e[48;5;232m${row}\e[0m"
        fi
        ((i += 1))
    done
}

docker_watch_psa() {
    while :; do
        # Fetch result before clearing as the command can be slow. Without this,
        # there will be a blank cleared screen while the command finishes.
        docker_psa_result="$(docker_psa)"
        clear
        echo "${docker_psa_result}"
        sleep 10
    done
}

docker_image_prune() {
    # Use --force option to skip confirmation prompt.
    docker image prune --force

    # Use `docker image prune --all' for removing dangling and ununsed images
    # (images not referenced by any container).
    #
    # Keep images from about the last three months.
    docker image prune --all --filter="until=2160h"
}

alias_docker() {
    require_docker

    # Run docker only if is not already running.
    if (! command docker stats --no-stream &>/dev/null); then
        if [[ "${OSTYPE}" == "darwin"* ]]; then
            # Record that a Claude session opened Docker, so its hook quits Docker when the reply ends.
            if [[ -n "${CLAUDE_CODE_SESSION_ID}" ]]; then
                "${HOME}/.claude/hooks/quit_apps_when_reply_ends.py" --record "Docker"
            fi

            open "/Applications/Docker.app"

            # Wait until docker daemon is running and has completed initialization.
            # Give up once a slow start is no longer the likely cause, since a crashed Docker never gets ready.
            local deadline=$((SECONDS + 120))
            echo -n "Waiting for docker."
            while (! command docker stats --no-stream &>/dev/null); do
                if [[ "${SECONDS}" -ge "${deadline}" ]]; then
                    echo ""
                    echo "Docker never became ready. Try restarting it: command docker desktop restart" >&2
                    return 1
                fi

                echo -n "."
                sleep 1
            done
            echo ""
        else
            echo "docker is not running"
            return
        fi
    fi

    local started_epoch
    started_epoch="$(date +%s)"
    command docker "${@}"
    local docker_status=$?

    # Tell a Claude session when its command failed because another session quit Docker.
    if [[ "${docker_status}" -ne 0 && -n "${CLAUDE_CODE_SESSION_ID}" ]]; then
        "${HOME}/.claude/hooks/quit_apps_when_reply_ends.py" --explain "Docker" "${started_epoch}"
    fi

    return "${docker_status}"
}

alias attach="docker attach"
alias dc="alias_docker"
alias docker="alias_docker"
alias img="clear; docker images; echo; docker ps -a"
alias pause="docker pause"
alias prune_docker="docker_image_prune"
alias psa="docker_psa"
alias psaw="docker_watch_psa"
alias rmi="clear; docker rmi"
alias stop="docker stop"
alias wpsa="docker_watch_psa"
