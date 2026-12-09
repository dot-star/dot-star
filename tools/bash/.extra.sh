# Include extras when available.
if [ -r ~/.dot-star/tools/bash/extra.sh ]; then
    . ~/.dot-star/tools/bash/extra.sh || DOTSTAR_STARTUP_FAILED=1
fi

# Include machine-local extras, tracked in no repo, when available.
if [ -r ~/.dot-star/tools/bash/extra.local.sh ]; then
    . ~/.dot-star/tools/bash/extra.local.sh || DOTSTAR_STARTUP_FAILED=1
fi
