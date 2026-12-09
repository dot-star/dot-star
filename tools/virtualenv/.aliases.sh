# Virtual Environment aliases

alias freeze="pip freeze"
alias install="pip install"

if [[ -f "/usr/local/bin/virtualenvwrapper.sh" ]]; then
    source "/usr/local/bin/virtualenvwrapper.sh"
fi
