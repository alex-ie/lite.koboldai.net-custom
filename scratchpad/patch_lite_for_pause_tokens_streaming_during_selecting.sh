# ==============================================================================
# Patch: Preserve active text selection while streaming in KoboldAI Lite
# ==============================================================================
# WHY:
#   During SSE streaming, incoming tokens overwrite `.pending_text.innerHTML`
#   (in `update_pending_stream_displays()`) and/or container `.innerHTML` (in
#   `render_gametext()`), plus reassign `gametext.contentEditable` on every
#   tick—immediately collapsing any text highlight the user is dragging or
#   copying (`Ctrl+C`) across Classic Theme, Aesthetic/Chat, or Corpo UI.
#
# WHAT THIS DOES (Combined Patch 1 + Patch 2):
#   1. All-UI Selection Hooks (`STORY_OUTPUT_IDS`):
#      - Tracks pointer drag (`mousedown`/`mouseup`) and active non-collapsed
#        `window.getSelection()` across `#gametext` (Classic), `#chat_msg_body`
#        (Chat/Instruct/Messenger), and `#corpo_body` (Corpo UI).
#   2. Lightweight Stream Guard (`update_pending_stream_displays()`):
#      - Checks `has_active_gametext_selection()` before overwriting
#        `.pending_text.innerHTML` or calling `render_gametext(false, false)`,
#        deferring the update and pausing autoscroll while text is selected.
#   3. Full Render Guard (`render_gametext()`):
#      - Only updates `gametext.contentEditable` when `isContentEditable`
#        actually changes (avoiding selection resets on no-op assignments).
#      - Skips replacing `#gametext`, `#chat_msg_body`, or `#corpo_body`
#        `.innerHTML` while streaming (`pending_response_id != ""` or
#        `synchro_pending_stream != ""`) and a selection is active.
#   4. Automatic Flush & Re-gzip:
#      - Flushes the deferred render immediately on `mouseup` / `selectionchange`
#        once the selection collapses (or when generation finishes), and
#        regenerates `~/Music/lite/index.html.gz` for `llama-server --path`.
#
# USAGE / AFTER UPDATING LITE:
#   1. Apply on top of your existing `~/Music/lite/index.html` (after Task 12's
#      base selection hooks are present).
#   2. Hard-reload the browser tab (`Ctrl+Shift+R`) to bypass cached `.gz`.
# ==============================================================================


python3 -c '
import pathlib, gzip, shutil

p = pathlib.Path.home() / "Music/lite/index.html"
txt = p.read_text(encoding="utf-8")

# 1. Expand selection hooks & checker to cover #gametext, #chat_msg_body, and #corpo_body
old_hooks = """\tfunction ensure_gametext_selection_hooks()
\t{
\t\tif (gametext_selection_hooks_attached) return;
\t\tconst gt = document.getElementById("gametext");
\t\tif (!gt) return;
\t\tgametext_selection_hooks_attached = true;

\t\tgt.addEventListener("mousedown", () => {
\t\t\tgametext_pointer_selecting = true;
\t\t}, { passive: true });

\t\twindow.addEventListener("mouseup", () => {
\t\t\tif (!gametext_pointer_selecting) return;
\t\t\tgametext_pointer_selecting = false;
\t\t\tif (deferred_gametext_render && !has_active_gametext_selection()) {
\t\t\t\tdeferred_gametext_render = false;
\t\t\t\trender_gametext(false, false);
\t\t\t}
\t\t}, { passive: true });

\t\tdocument.addEventListener("selectionchange", () => {
\t\t\tif (deferred_gametext_render && !gametext_pointer_selecting && !has_active_gametext_selection()) {
\t\t\t\tdeferred_gametext_render = false;
\t\t\t\trender_gametext(false, false);
\t\t\t}
\t\t});
\t}

\tfunction has_active_gametext_selection()
\t{
\t\tif (gametext_pointer_selecting) return true;
\t\tconst sel = window.getSelection();
\t\tif (!sel || sel.isCollapsed || sel.rangeCount === 0) return false;
\t\tconst gt = document.getElementById("gametext");
\t\tif (!gt) return false;
\t\tconst range = sel.getRangeAt(0);
\t\treturn gt.contains(range.commonAncestorContainer) || gt.contains(sel.anchorNode);
\t}"""

new_hooks = """\tconst STORY_OUTPUT_IDS = ["gametext", "chat_msg_body", "corpo_body"];

\tfunction ensure_gametext_selection_hooks()
\t{
\t\tif (gametext_selection_hooks_attached) return;
\t\tconst targets = STORY_OUTPUT_IDS.map(id => document.getElementById(id)).filter(Boolean);
\t\tif (targets.length === 0) return;
\t\tgametext_selection_hooks_attached = true;

\t\tfor (const el of targets) {
\t\t\tel.addEventListener("mousedown", () => {
\t\t\t\tgametext_pointer_selecting = true;
\t\t\t}, { passive: true });
\t\t}

\t\twindow.addEventListener("mouseup", () => {
\t\t\tif (!gametext_pointer_selecting) return;
\t\t\tgametext_pointer_selecting = false;
\t\t\tif (deferred_gametext_render && !has_active_gametext_selection()) {
\t\t\t\tdeferred_gametext_render = false;
\t\t\t\trender_gametext(false, false);
\t\t\t}
\t\t}, { passive: true });

\t\tdocument.addEventListener("selectionchange", () => {
\t\t\tif (deferred_gametext_render && !gametext_pointer_selecting && !has_active_gametext_selection()) {
\t\t\t\tdeferred_gametext_render = false;
\t\t\t\trender_gametext(false, false);
\t\t\t}
\t\t});
\t}

\tfunction has_active_gametext_selection()
\t{
\t\tif (gametext_pointer_selecting) return true;
\t\tconst sel = window.getSelection();
\t\tif (!sel || sel.isCollapsed || sel.rangeCount === 0) return false;
\t\tconst range = sel.getRangeAt(0);
\t\treturn STORY_OUTPUT_IDS.some(id => {
\t\t\tconst el = document.getElementById(id);
\t\t\treturn el && (el.contains(range.commonAncestorContainer) || el.contains(sel.anchorNode));
\t\t});
\t}"""

# 2. Avoid resetting contentEditable if its value has not changed, and initialize selection hooks early
old_top = """\tfunction render_gametext(save=true, force_scroll=true)
\t{
\t\tdocument.getElementById("gametext").contentEditable = (document.getElementById("allowediting").checked && pending_response_id=="");"""

new_top = """\tfunction render_gametext(save=true, force_scroll=true)
\t{
\t\tensure_gametext_selection_hooks();
\t\tconst gtEl = document.getElementById("gametext");
\t\tconst wantEditable = (document.getElementById("allowediting").checked && pending_response_id=="");
\t\tif (gtEl.isContentEditable !== wantEditable) {
\t\t\tgtEl.contentEditable = wantEditable;
\t\t}"""

# 3. Guard Corpo UI (#corpo_body) during streaming selection
old_corpo = """\t\t\telse
\t\t\t{
\t\t\t\tdocument.getElementById("corpo_welcome").classList.add("hidden");
\t\t\t\tlet textToRender = concat_gametext(false, "", "", "", true);
\t\t\t\tdocument.getElementById("corpo_body").innerHTML = render_corpo_ui(textToRender);
\t\t\t\tcorpoedit_resize_input();
\t\t\t}"""

new_corpo = """\t\t\telse
\t\t\t{
\t\t\t\tdocument.getElementById("corpo_welcome").classList.add("hidden");
\t\t\t\tif (pending_response_id != "" && has_active_gametext_selection()) {
\t\t\t\t\tdeferred_gametext_render = true;
\t\t\t\t} else {
\t\t\t\t\tdeferred_gametext_render = false;
\t\t\t\t\tlet textToRender = concat_gametext(false, "", "", "", true);
\t\t\t\t\tdocument.getElementById("corpo_body").innerHTML = render_corpo_ui(textToRender);
\t\t\t\t\tcorpoedit_resize_input();
\t\t\t\t}
\t\t\t}"""

# 4. Guard Enhanced Chat / Instruct / Messenger (#chat_msg_body) during streaming selection
old_chat = """\t\t\t} else {
\t\t\t\ttextToRender = concat_gametext(false, "", "", "", true);
\t\t\t\tif((localsettings.opmode==3 && localsettings.gui_type_chat==1) ||
\t\t\t\t(localsettings.opmode==4 && localsettings.gui_type_instruct==1))
\t\t\t\t{
\t\t\t\t\tdocument.getElementById("chat_msg_body").innerHTML = render_messenger_ui(textToRender);
\t\t\t\t}
\t\t\t\telse
\t\t\t\t{
\t\t\t\t\tdocument.getElementById("chat_msg_body").innerHTML = render_aesthetic_ui(textToRender,false);
\t\t\t\t}
\t\t\t}"""

new_chat = """\t\t\t} else {
\t\t\t\tif (pending_response_id != "" && has_active_gametext_selection()) {
\t\t\t\t\tdeferred_gametext_render = true;
\t\t\t\t} else {
\t\t\t\t\tdeferred_gametext_render = false;
\t\t\t\t\ttextToRender = concat_gametext(false, "", "", "", true);
\t\t\t\t\tif((localsettings.opmode==3 && localsettings.gui_type_chat==1) ||
\t\t\t\t\t(localsettings.opmode==4 && localsettings.gui_type_instruct==1))
\t\t\t\t\t{
\t\t\t\t\t\tdocument.getElementById("chat_msg_body").innerHTML = render_messenger_ui(textToRender);
\t\t\t\t\t}
\t\t\t\t\telse
\t\t\t\t\t{
\t\t\t\t\t\tdocument.getElementById("chat_msg_body").innerHTML = render_aesthetic_ui(textToRender,false);
\t\t\t\t\t}
\t\t\t\t}
\t\t\t}"""

for name, a, b in [("hooks", old_hooks, new_hooks), ("top", old_top, new_top), ("corpo", old_corpo, new_corpo), ("chat", old_chat, new_chat)]:
    assert txt.count(a) == 1, f"Failed matching block: {name} (count={txt.count(a)})"
    txt = txt.replace(a, b, 1)

p.write_text(txt, encoding="utf-8")
with open(p, "rb") as f_in, gzip.open(str(p) + ".gz", "wb") as f_out:
    shutil.copyfileobj(f_in, f_out)
print("Patched selection protection across all UI modes and regenerated index.html.gz")
' | tee >(xsel -b)


python3 -c '
import pathlib, gzip, shutil

p = pathlib.Path.home() / "Music/lite/index.html"
txt = p.read_text(encoding="utf-8")

# 1. Guard update_pending_stream_displays() when user has an active selection inside story output
old_stream_fn = """\tfunction update_pending_stream_displays()
\t{
\t\t//lightweight function to only update pending streamed text"""

new_stream_fn = """\tfunction update_pending_stream_displays()
\t{
\t\tensure_gametext_selection_hooks();
\t\tif (has_active_gametext_selection()) {
\t\t\tdeferred_gametext_render = true;
\t\t\treturn;
\t\t}
\t\t//lightweight function to only update pending streamed text"""

# 2. Also treat synchro_pending_stream != "" as active streaming inside render_gametext()
old_check = """pending_response_id != "" && has_active_gametext_selection()"""
new_check = """(pending_response_id != "" || synchro_pending_stream != "") && has_active_gametext_selection()"""

assert txt.count(old_stream_fn) == 1, f"Expected 1 stream fn match, found {txt.count(old_stream_fn)}"
assert txt.count(old_check) == 3, f"Expected 3 render checks, found {txt.count(old_check)}"

txt = txt.replace(old_stream_fn, new_stream_fn, 1).replace(old_check, new_check)
p.write_text(txt, encoding="utf-8")

with open(p, "rb") as f_in, gzip.open(str(p) + ".gz", "wb") as f_out:
    shutil.copyfileobj(f_in, f_out)

print("Patched update_pending_stream_displays() + render_gametext() and regenerated index.html.gz")
' | tee >(xsel -b)

