# ==============================================================================
# Patch: Preserve untouched original images in KoboldAI Lite (~/Music/lite)
# ==============================================================================
# WHY:
#   By default, KoboldAI Lite downscales uploaded images (512px or 960px max),
#   snaps them to 5 fixed aspect ratios (letterboxing with black bars or
#   center-cropping), and re-encodes them as 0.5-quality JPEG.
#
# WHAT THIS DOES:
#   Patches `self_upload_file_dispatch` in ~/Music/lite/index.html so that:
#   - "Embed images in high resolution" (localsettings.img_allowhd) ON:
#       Passes the original `data:image/...` URI straight through with zero
#       resizing, upscaling, letterboxing/cropping, or JPEG re-compression.
#   - "Embed images in high resolution" OFF:
#       Keeps default 512px compressed JPEG behavior (avatars/thumbnails are
#       also untouched).
#   - Automatically creates `index.html.bak` (once) and regenerates
#     `index.html.gz` (required by `llama-server --path`).
#
# USAGE / AFTER UPDATING LITE:
#   1. Run this script whenever you download a fresh `index.html`.
#   2. Hard-reload the browser tab (`Ctrl+Shift+R`) to bypass cached `.gz`.
#   3. Ensure "Embed images in high resolution" is checked in Lite's settings.
#
# ROLLBACK:
#   mv ~/Music/lite/index.html.bak ~/Music/lite/index.html && gzip -kf ~/Music/lite/index.html
# ==============================================================================

python3 -c '
import pathlib, gzip, shutil

p = pathlib.Path.home() / "Music/lite/index.html"
if not p.with_suffix(".html.bak").exists():
    shutil.copy2(p, p.with_suffix(".html.bak"))

txt = p.read_text(encoding="utf-8")

# Clean up earlier compressImage snippet if present
old_snippet = """\t\t\t\tif(localsettings.img_allowhd && typeof inputDataUri === "string" && inputDataUri.startsWith("data:image/"))
\t\t\t\t{
\t\t\t\t\tonDone(inputDataUri, aspectratio);
\t\t\t\t\treturn;
\t\t\t\t}\n"""
txt = txt.replace(old_snippet, "")

target = """\t\tlet imgres = localsettings.img_allowhd?VHD_RES_PX:NO_HD_RES_PX;
\t\tcompressImage(origImg, (newDataUri, outAspect) => {"""

replacement = """\t\tconst onImgReady = (newDataUri, outAspect) => {"""

target_end = """\t\t\telse if(outAspect>1.4)
\t\t\t{
\t\t\t\timage_db[imgid].aspect = 2; //landscape
\t\t\t}
\t\t}, false, imgres, true);"""

replacement_end = """\t\t\telse if(outAspect>1.4)
\t\t\t{
\t\t\t\timage_db[imgid].aspect = 2; //landscape
\t\t\t}
\t\t};
\t\tif (localsettings.img_allowhd && typeof origImg === "string" && origImg.startsWith("data:image/"))
\t\t{
\t\t\tlet tmpImg = new Image();
\t\t\ttmpImg.onload = () => onImgReady(origImg, tmpImg.width / tmpImg.height);
\t\t\ttmpImg.src = origImg;
\t\t}
\t\telse
\t\t{
\t\t\tlet imgres = localsettings.img_allowhd?VHD_RES_PX:NO_HD_RES_PX;
\t\t\tcompressImage(origImg, onImgReady, false, imgres, true);
\t\t}"""

assert txt.count(target) == 1 and txt.count(target_end) == 1, "Target block mismatch!"
txt = txt.replace(target, replacement, 1).replace(target_end, replacement_end, 1)
p.write_text(txt, encoding="utf-8")

with open(p, "rb") as f_in, gzip.open(str(p) + ".gz", "wb") as f_out:
    shutil.copyfileobj(f_in, f_out)

print("Successfully patched upload handler and regenerated ~/Music/lite/index.html.gz")
' | tee >(xsel -b)

