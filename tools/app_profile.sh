# Source from the worktree root. The Python reader validates keys and paths,
# quotes each value and never executes shell code from a profile or APP input.
_profile_exports=$(python3 tools/app_profile.py) || return 1
eval "$_profile_exports"
unset _profile_exports
