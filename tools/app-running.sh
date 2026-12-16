# spec: ../../AGENTS.md § Coordination; tests: app-running.test.mjs

INSTALLED_CLIPEDGE_ARGS='^/(.*/)?Applications/ClipEdge\.app/Contents/MacOS/ClipEdge( |$)'
FIXTURE_CLIPEDGE_ARGS='^/(.*/)?ClipEdge\.app/Contents/MacOS/ClipEdge --demo( |$)'
PASTE_TARGET_ARGS='^/(.*/)?PasteTarget\.app/Contents/MacOS/PasteTarget( |$)'

pids_named_with_args() {
    local process_name=$1 args_pattern=$2 pid args
    for pid in $(pgrep -x "$process_name"); do
        args=$(ps -o args= -p "$pid") && [[ $args =~ $args_pattern ]] && echo "$pid"
    done
    return 0
}
installed_clipedge_pids() { pids_named_with_args ClipEdge "$INSTALLED_CLIPEDGE_ARGS"; }
fixture_clipedge_pids() { pids_named_with_args ClipEdge "$FIXTURE_CLIPEDGE_ARGS"; }
paste_target_pids() { pids_named_with_args PasteTarget "$PASTE_TARGET_ARGS"; }

any_running() { local list_pids=$1; [[ -n $("$list_pids") ]]; }
stop_each() {
    local list_pids=$1 pid
    for pid in $("$list_pids"); do kill -TERM "$pid" 2>/dev/null; done
    return 0
}
