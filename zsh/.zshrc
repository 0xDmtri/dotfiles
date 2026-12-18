# Created by Zap installer — plugins & prompt
[ -f "${XDG_DATA_HOME:-$HOME/.local/share}/zap/zap.zsh" ] && source "${XDG_DATA_HOME:-$HOME/.local/share}/zap/zap.zsh"
plug "zsh-users/zsh-autosuggestions"
plug "zap-zsh/supercharge"
plug "zap-zsh/satoshi-prompt"
plug "zsh-users/zsh-syntax-highlighting"
plug "wintermi/zsh-brew"
plug "wintermi/zsh-lsd"
plug "wintermi/zsh-rust"

# Init zfunc completions
fpath+=~/.zfunc

# Load and initialise completion system
autoload -Uz compinit
compinit

# Fuzzy find
source <(fzf --zsh)

# CD replacement
eval "$(zoxide init zsh)"

# Bun completions (interactive-only)
[ -s "/Users/dmtri/.bun/_bun" ] && source "/Users/dmtri/.bun/_bun"

# Aliases
alias ssh-agent="/opt/homebrew/bin/ssh-agent"
alias ssh-add="/opt/homebrew/bin/ssh-add"
alias vim="nvim"
alias fucksleep="caffeinate -d -i -s"

# Ethereum RPC default endpoints
export RPC_WS="ws://127.0.0.1:8546"
export RPC_URL="http://127.0.0.1:8545"

# Secrets (API keys, tokens — not tracked by git)
[ -f "$HOME/.secrets" ] && source "$HOME/.secrets"

# ────────────────────────────────────────
# SSH-agent startup and Vigor preflight
# Keep the stable socket, but only publish replacements after keys are loaded.
export SSH_AUTH_SOCK="$HOME/.ssh/ssh_auth_sock"

_dwf_ensure_ssh_agent() {
    emulate -L zsh
    local mode=${1:-quiet}
    local agent=/opt/homebrew/bin/ssh-agent add=/opt/homebrew/bin/ssh-add
    local shared="$HOME/.ssh/ssh_auth_sock" stamp="$HOME/.ssh/ssh_agent_install"
    local lock_fd installed recorded old candidate pending stamp_tmp output pid key probe=2 retire_pid seed_ok=1
    local -a keys
    export SSH_AUTH_SOCK="$shared"

    if [[ ! -x "$agent" || ! -x "$add" ]]; then
        [[ "$mode" == quiet ]] || print -u2 'Homebrew OpenSSH is unavailable.'
        return 1
    fi
    installed="${agent:A}:$(/usr/bin/stat -f '%i:%m' "${agent:A}")" || return 1

    # Do not hold the lock indefinitely if another terminal is unlocking a key.
    zmodload zsh/system || return 1
    ( umask 077; : >> "$HOME/.ssh/ssh_agent_start.lock" ) || return 1
    if ! zsystem flock -t 5 -i 0.05 -f lock_fd "$HOME/.ssh/ssh_agent_start.lock"; then
        "$add" -l >/dev/null 2>&1 && return 0
        [[ "$mode" == quiet ]] || print -u2 'Another terminal is setting up the SSH agent. Try again after it finishes.'
        return 1
    fi

    {
        [[ ! -r "$stamp" ]] || recorded=$(<"$stamp")
        old=$(/usr/bin/readlink "$shared")
        "$add" -l >/dev/null 2>&1
        probe=$?
        if (( probe == 0 )) && [[ "$recorded" == "$installed|$old" ]]; then
            return 0
        fi

        for key in "$HOME/.ssh/id_ed25519" "$HOME/.ssh/id_ecdsa"; do
            [[ ! -f "$key" ]] || keys+=("$key")
        done
        if (( ! ${#keys} )); then
            (( probe == 0 )) && return 0
            [[ "$mode" == quiet ]] || print -u2 'No configured SSH identity files were found.'
            return 1
        fi

        # An explicit candidate socket lets the old agent keep serving requests
        # while the replacement is tested. These paths are private to this user.
        local token
        token=$(/usr/bin/uuidgen) || return 1
        candidate="$HOME/.ssh/.agent.$token.sock"
        pending="$shared.new.$token"
        stamp_tmp="$stamp.new.$token"
        output=$("$agent" -a "$candidate" -s) || return 1
        pid=${${output#*SSH_AGENT_PID=}%%;*}

        for key in "${keys[@]}"; do
            if [[ "$mode" == quiet ]]; then
                SSH_AUTH_SOCK="$candidate" SSH_ASKPASS_REQUIRE=force SSH_ASKPASS=/usr/bin/false \
                    "$add" "$key" </dev/null >/dev/null 2>&1 || { seed_ok=0; break; }
            else
                SSH_AUTH_SOCK="$candidate" "$add" "$key" || { seed_ok=0; break; }
            fi
        done
        if (( ! seed_ok )) || ! SSH_AUTH_SOCK="$candidate" "$add" -l >/dev/null 2>&1; then
            (( probe == 0 )) && return 0
            [[ "$mode" == quiet ]] || print -u2 'Could not unlock the configured SSH keys. The previous agent was not replaced.'
            return 1
        fi
        if ! ( umask 077; print -r -- "$installed|$candidate" > "$stamp_tmp" ) ||
           ! /bin/ln -s "$candidate" "$pending" ||
           ! /bin/mv -f "$pending" "$shared"; then
            (( probe == 0 )) && return 0
            [[ "$mode" == quiet ]] || print -u2 'Could not update the stable SSH agent socket.'
            return 1
        fi
        # Once published, leave the replacement running even if writing the stamp fails.
        pid=''
        /bin/mv -f "$stamp_tmp" "$stamp" || return 1

        # Retire only the previous ssh-agent holding the socket we just replaced.
        if [[ -n "$old" && "$old" != "$candidate" && -S "$old" ]]; then
            retire_pid=$(/usr/sbin/lsof -t -a -u "$UID" -c '/^ssh-agent$/' -- "$old" 2>/dev/null)
            if [[ "$retire_pid" == <-> ]] && (( retire_pid > 1 )); then
                kill -TERM "$retire_pid" 2>/dev/null || true
            fi
        fi
        return 0
    } always {
        if [[ "$pid" == <-> ]] && (( pid > 1 )); then
            kill -TERM "$pid" 2>/dev/null || true
        fi
        [[ -z "$pending" ]] || /bin/rm -f "$pending"
        [[ -z "$stamp_tmp" ]] || /bin/rm -f "$stamp_tmp"
        zsystem flock -u "$lock_fd"
    }
}

# First-hop SSH can find the FIDO key on disk even when the forwarded
# agent does not have it. Load the key handle before opening either Vigor hop.
_dwf_vigor_agent_ready() {
    emulate -L zsh
    local add=/opt/homebrew/bin/ssh-add key="$HOME/.ssh/id_ed25519_sk"
    local fp loaded
    _dwf_ensure_ssh_agent interactive || return 1
    [[ -f "$key" ]] || return 0
    if [[ -r "$key.pub" ]]; then
        fp=$(/opt/homebrew/bin/ssh-keygen -lf "$key.pub" 2>/dev/null)
        fp=(${(z)fp})
        fp=${fp[2]}
        loaded=$("$add" -l 2>/dev/null)
        [[ -z "$fp" || "$loaded" != *" $fp "* ]] || return 0
    fi
    "$add" "$key" || {
        print -u2 'Could not load the Vigor security key into the forwarded SSH agent.'
        return 1
    }
}

# Preserve the original private shortcut definitions and their SSH flags.
_dwf_wrap_vigor_aliases() {
    local name
    for name in vigor vigor-old; do
        if (( ${+aliases[$name]} )) && [[ "${aliases[$name]}" != '_dwf_vigor_agent_ready && '* ]]; then
            alias "$name=_dwf_vigor_agent_ready && ${aliases[$name]}"
        fi
    done
}
_dwf_wrap_vigor_aliases
_dwf_ensure_ssh_agent quiet || true

export PATH="/Users/dmtri/.nanocode/bin:$PATH"
