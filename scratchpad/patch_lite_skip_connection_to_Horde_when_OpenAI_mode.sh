# ==============================================================================
# Patch: Block background AI Horde model fetches unless AI Horde is selected
# ==============================================================================
# WHY:
#   Even with startup auto-connect disabled, secondary callers (such as opening
#   the endpoint modal, loading a session, or resetting settings) invoke
#   `fetch_horde_models()`, triggering a delayed "Failed to fetch models!"
#   error popup whenever AI Horde is unreachable or unused.
#
# WHAT THIS DOES:
#   - Guards `fetch_horde_models()` at its entry point so it returns early
#     whenever `customapidropdown.value != "0"` (i.e. OpenAI Compatible API,
#     KoboldCpp, Claude, Gemini, etc. are selected).
#   - Keeps manual AI Horde usage 100% functional: switching the provider
#     dropdown to "AI Horde" (`value == "0"`) lets `fetch_horde_models()` run
#     normally.
#   - Regenerates `~/Music/lite/index.html.gz` for `llama-server --path`.
#
# USAGE / AFTER UPDATING LITE:
#   1. Run this patch on `~/Music/lite/index.html` (replaces the need for any
#      separate guard inside `display_horde_models()`).
#   2. Hard-reload the browser tab (`Ctrl+Shift+R`) to bypass cached `.gz`.
# ==============================================================================


python3 -c '
import pathlib, gzip, shutil

p = pathlib.Path.home() / "Music/lite/index.html"
txt = p.read_text(encoding="utf-8")

target = """\tfunction fetch_horde_models(onDoneCallback)
\t{
\t\tif(localflag)"""

replacement = """\tfunction fetch_horde_models(onDoneCallback)
\t{
\t\tif (document.getElementById("customapidropdown").value != "0") {
\t\t\treturn;
\t\t}
\t\tif(localflag)"""

assert txt.count(target) == 1, f"Expected 1 match, found {txt.count(target)}"
p.write_text(txt.replace(target, replacement, 1), encoding="utf-8")

with open(p, "rb") as f_in, gzip.open(str(p) + ".gz", "wb") as f_out:
    shutil.copyfileobj(f_in, f_out)

print("Patched fetch_horde_models() and regenerated index.html.gz")
' | tee >(xsel -b)

