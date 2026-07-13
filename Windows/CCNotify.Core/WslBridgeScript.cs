namespace CCNotify.Core;

public static class WslBridgeScript
{
    public const string Marker = "ccnotify:managed-wsl-bridge:v1";

    public static string Contents => $$"""
        #!/bin/sh
        # {{Marker}}
        # One fail-open bridge shared by every CLI adapter in this distribution.
        set -u

        provider="claude"
        payload_argument="0"
        payload=""
        while [ "$#" -gt 0 ]; do
          case "$1" in
            --provider)
              [ "$#" -ge 2 ] || exit 0
              provider="$2"
              shift 2
              ;;
            --payload-argument)
              payload_argument="1"
              shift
              if [ "$#" -gt 0 ]; then
                payload="$1"
                shift
              fi
              ;;
            *) shift ;;
          esac
        done

        config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/ccnotify"
        exe_path=""
        distribution=""
        [ -f "$config_dir/exe-path" ] && IFS= read -r exe_path < "$config_dir/exe-path"
        [ -f "$config_dir/distribution" ] && IFS= read -r distribution < "$config_dir/distribution"
        [ -n "$exe_path" ] && [ -f "$exe_path" ] || exit 0

        if [ "$payload_argument" = "0" ]; then
          payload="$(cat)"
        fi
        set -- "$exe_path" --hook --provider "$provider" --from-wsl \
          --distribution "$distribution" --linux-cwd "$PWD"
        if [ -n "${WT_SESSION:-}" ]; then
          set -- "$@" --wt-session "$WT_SESSION"
        fi
        printf '%s' "$payload" | "$@" >/dev/null 2>&1 || true
        if [ "$provider" = "gemini" ]; then
          # Gemini's command-hook protocol expects a JSON response.
          printf '{}\n'
        fi
        exit 0
        """;
}
