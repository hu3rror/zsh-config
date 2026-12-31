if command_is_available bat; then
    export PAGER="bat"
elif command_is_available less; then
    export PAGER="less"
fi

if command_is_available winc; then
    export EDITOR="winc --wait"
    export VISUAL="winc --wait"
elif command_is_available nvim; then
    export EDITOR="nvim"
    export VISUAL="nvim"
elif command_is_available vim; then
    export EDITOR="vim"
    export VISUAL="vim"
else
    export EDITOR="nano"
    export VISUAL="nano"
fi

if command_is_available nvim; then
    export MANPAGER="nvim +Man! --cmd 'let paging=1'"
fi
