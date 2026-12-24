"""Read flushed explorer events. Never infer success from the workflow status."""
from pathlib import Path
import sys


def report(root):
    def lines(name):
        path = root / name
        return path.read_text(encoding="utf8", errors="replace").splitlines() if path.is_file() else []

    screens = {}
    edges, issues, actions = [], [], []
    end = "interrupted"
    for line in lines("crawl.log"):
        fields = line.split("\t", 3)
        if len(fields) != 4:
            continue
        step, sig, category, detail = fields
        if category == "screen":
            screens[sig] = detail.split("\t")[0]
        elif category == "edge":
            action, _, target = detail.partition("\t")
            edges.append((sig, target, action))
        elif category == "action":
            actions.append(f"step {step} on {sig}  {detail}")
        elif category == "anomaly":
            issues.append(f"step {step} on {sig}  {detail}")
        elif category == "done":
            end = detail
    print("# Accessibility traversal\n")
    print(f"{len(screens)} screens, {len(actions)} attempted actions, {len(edges)} observed transitions. Ended with {end}.\n")
    for sig, n in screens.items():
        text = lines(f"screen_{n}.txt")
        if not (root/f"screen_{n}.png").is_file():
            issues.append(f"screen {n} missing screenshot")
        print(f"- [Screen {n}](screen_{n}.png)  {len(text)} labeled elements  {sig}")
    for origin, target, action in edges:
        print(f"- {screens.get(origin, '?')} → {screens.get(target, '?')}  {action}")
    print("\n## Evidence\n")
    crash = lines("crash_summary.txt")[:10] + lines("GPTCompat16_missing.log")[:3]
    for line in lines("GPTCompat16.log"):
        if "missing selector" in line and any(s in line for s in (
                " cc_missingSafetyScalar]", " cc_missingRect]", " cc_missingDouble]")):
            continue  # Deliberate calls in T_Safety.m are tracked by their own checks.
        if any(w in line for w in ("missing selector", "fatal signal=", "uncaught ", "missing API:")):
            issues.append(line)
    if not screens:
        issues.append("No screen inventory was collected.")
    if not end or end == "interrupted":
        issues.append("No completion marker.")
    if crash:
        print("Crash evidence. The last attempted action establishes timing only.\n")
    if actions:
        print(f"Last action recorded  {actions[-1]}\n")
    for line in (issues + crash)[:60]:
        print("- " + line.replace("\t", " ")[:380])
    if not issues and not crash:
        print("No recorded anomalies.")


if __name__ == "__main__":
    report(Path(sys.argv[1]))
