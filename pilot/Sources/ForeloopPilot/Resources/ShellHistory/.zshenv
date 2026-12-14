if [[ -n ${FORELOOP_USER_ZDOTDIR+present} ]]; then
    ZDOTDIR=$FORELOOP_USER_ZDOTDIR
else
    unset ZDOTDIR
fi
if [[ -r ${ZDOTDIR:-$HOME}/.zshenv ]]; then
    builtin source -- "${ZDOTDIR:-$HOME}/.zshenv"
fi

if [[ -o interactive && -n $FORELOOP_HISTORY_RECEIVER && -n $FORELOOP_HISTORY_SESSION ]]; then
    _foreloop_record_history() {
        [[ -n $1 && $1 != ' '* ]] || return 0
        (builtin printf '%s\0%s\0%s\0' "$FORELOOP_HISTORY_PROJECT" "$PWD" "$1" |
            "$FORELOOP_HISTORY_RECEIVER" --record-shell-history "$FORELOOP_HISTORY_SESSION" 2>/dev/null) &!
        return 0
    }

    _foreloop_install_history_hook() {
        precmd_functions=(${precmd_functions:#_foreloop_install_history_hook})
        builtin unfunction _foreloop_install_history_hook
        autoload -Uz add-zsh-hook
        add-zsh-hook preexec _foreloop_record_history
        return 0
    }

    typeset -ga precmd_functions
    precmd_functions+=(_foreloop_install_history_hook)
fi

if [[ -o interactive && -n $FORELOOP_CARD_NONCE ]]; then
    typeset -g _foreloop_card_nonce=$FORELOOP_CARD_NONCE
    unset FORELOOP_CARD_NONCE

    _foreloop_card_begin() {
        local payload
        [[ -n $1 && $1 != ' '* && ${#1} -le 8192 ]] || return 0
        payload=$(builtin printf '%s\0%s' "$PWD" "$1" | /usr/bin/base64) || return 0
        builtin printf '\033_FLCARD;%s;B;%s\033\\' "$_foreloop_card_nonce" "$payload" >/dev/tty
    }
    _foreloop_card_finish() {
        local result=$?
        builtin printf '\033_FLCARD;%s;D;%d\033\\' "$_foreloop_card_nonce" "$result" >/dev/tty
        return $result
    }
    _foreloop_install_card_hooks() {
        precmd_functions=(${precmd_functions:#_foreloop_install_card_hooks})
        # A captured shell starts behind Foreloop's PTY relay, so Ghostty may not identify it at launch.
        if (( ! ${+_ghostty_integration_loaded} )) && [[ -r "$GHOSTTY_RESOURCES_DIR/shell-integration/zsh/ghostty-integration" ]]; then
            builtin source -- "$GHOSTTY_RESOURCES_DIR/shell-integration/zsh/ghostty-integration"
            _ghostty_precmd
        fi
        preexec_functions+=(_foreloop_card_begin)
        precmd_functions=(_foreloop_card_finish "${precmd_functions[@]}")
        builtin unfunction _foreloop_install_card_hooks
        return 0
    }
    typeset -ga precmd_functions preexec_functions
    precmd_functions+=(_foreloop_install_card_hooks)
fi
