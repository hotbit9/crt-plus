# zsh starts here because CRT Plus pointed ZDOTDIR at this folder. This file
# puts the user's own ZDOTDIR back (CRT_USER_ZDOTDIR, absent when they had
# none) and reads their .zshenv, so their startup files load as they would
# without CRT Plus. In an interactive shell it then puts CRT Plus's `open`
# (../bin) first on the PATH once their rc files have run, so a web page a
# program opens can show in the terminal's browser pane. The app decides
# each time whether it does; anything else goes to /usr/bin/open. Nothing
# here prints, and nothing here may stop the shell from starting.

'builtin' 'typeset' -g _crt_open_dir="${ZDOTDIR:-}/../bin"

if [[ -n "${CRT_USER_ZDOTDIR+X}" ]]; then
    'builtin' 'export' ZDOTDIR="$CRT_USER_ZDOTDIR"
    'builtin' 'unset' 'CRT_USER_ZDOTDIR'
else
    'builtin' 'unset' 'ZDOTDIR'
fi

{
    'builtin' 'typeset' _crt_user_zshenv="${ZDOTDIR-$HOME}/.zshenv"
    [[ ! -r "$_crt_user_zshenv" ]] || 'builtin' 'source' '--' "$_crt_user_zshenv"
} always {
    'builtin' 'unset' '_crt_user_zshenv'
    # The shell's first prompt comes after .zprofile, .zshrc and .zlogin, and
    # after /etc/zprofile, whose path_helper moves what the shell was given
    # to the end of the PATH: so the PATH changes there, once.
    if [[ -o 'interactive' && -x "$_crt_open_dir/open" ]]; then
        _crt_open_dir="${_crt_open_dir:A}"
        _crt_put_open_first() {
            'builtin' 'emulate' -L zsh
            path=("$_crt_open_dir" ${path:#${(b)_crt_open_dir}})
            precmd_functions=(${precmd_functions:#_crt_put_open_first})
            'builtin' 'unset' '_crt_open_dir'
            'builtin' 'unfunction' '_crt_put_open_first'
        }
        'builtin' 'typeset' -ga precmd_functions
        precmd_functions+=(_crt_put_open_first)
    else
        'builtin' 'unset' '_crt_open_dir'
    fi
}
