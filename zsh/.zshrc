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
# SSH-agent startup
#
# All shells share a Homebrew agent through this stable symlink.
# Replace it after an OpenSSH upgrade/reinstall, or when it stops responding.
export SSH_AUTH_SOCK="$HOME/.ssh/ssh_auth_sock"

() {
    local agent=/opt/homebrew/bin/ssh-agent
    local shared_socket="$HOME/.ssh/ssh_auth_sock"
    local stamp="$HOME/.ssh/ssh_agent_install"
    local pending_socket="$shared_socket.new.$$"
    local installed recorded current_socket agent_env lock_fd probe old_pid new_socket

    # No fallback to Apple's bundled agent. Include inode/mtime for reinstalls.
    [[ -x "$agent" && -x /opt/homebrew/bin/ssh-add ]] || return
    installed="${agent:A}:$(/usr/bin/stat -f '%i:%m' "${agent:A}")" || return

    # Serialize startup when multiple terminals open together.
    zmodload zsh/system || return
    ( umask 077; : >> "$HOME/.ssh/ssh_agent_start.lock" ) || return
    zsystem flock -t 5 -i 0.05 -f lock_fd "$HOME/.ssh/ssh_agent_start.lock" || return

    {
        [[ -r "$stamp" ]] && recorded=$(<"$stamp")
        current_socket=$(/usr/bin/readlink "$shared_socket")
        /opt/homebrew/bin/ssh-add -l >/dev/null 2>&1
        probe=$?
        # ssh-add returns 1 for a reachable, empty agent; 2 for no agent.
        if [[ "$recorded" != "$installed|$current_socket" ]] || (( probe == 2 )); then
            agent_env=$("$agent" -s) || return
            eval "$agent_env" >/dev/null
            # Publish the socket atomically; keep the old agent on setup failure.
            if ! ( umask 077; print -r -- "$installed|$SSH_AUTH_SOCK" > "$stamp" ) ||
               ! /bin/ln -sfn "$SSH_AUTH_SOCK" "$pending_socket" ||
               ! /bin/mv -f "$pending_socket" "$shared_socket"; then
                /bin/rm -f "$pending_socket"
                "$agent" -k >/dev/null 2>&1
                export SSH_AUTH_SOCK="$shared_socket"
                return 1
            fi
            new_socket="$SSH_AUTH_SOCK"
            export SSH_AUTH_SOCK="$shared_socket"

            # Retire only our ssh-agent holding the exact socket we replaced.
            # Discover the PID from the socket, never from an inherited/stale PID.
            if [[ -n "$current_socket" && "$current_socket" != "$new_socket" && -S "$current_socket" ]]; then
                old_pid=$(/usr/sbin/lsof -t -a -u "$UID" -c '/^ssh-agent$/' -- "$current_socket" 2>/dev/null)
                if [[ "$old_pid" == <-> && "$old_pid" != "$SSH_AGENT_PID" ]] && (( old_pid > 1 )); then
                    kill -TERM "$old_pid" 2>/dev/null
                fi
            fi
        fi
    } always {
        zsystem flock -u "$lock_fd"
    }

    # Passphrase prompts must not hold the startup lock. Target this new agent
    # directly in case another shell replaces the shared socket in the meantime.
    if [[ -n "$new_socket" ]]; then
        SSH_AUTH_SOCK="$new_socket" /opt/homebrew/bin/ssh-add "$HOME/.ssh/id_ed25519" "$HOME/.ssh/id_ecdsa" >/dev/null 2>&1
    fi
}
