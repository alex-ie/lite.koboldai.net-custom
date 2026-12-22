# KoboldAI Lite Customization Tasks (On Top of 2x-Step Sliders)

### COMPLETED TASKS

### 0. Widen Context Size and Max Output sliders with stepped 2x-doubling scales (DONE)

* **Goal:** Expand the **Context Size** slider range to `256`–`262144` (from `512`–`16384`) and the **Max Output** slider range to `4`–`32768` (from `16`–`2048`), using index-based stepped scales where each pair of steps doubles the token count and the first step of each pair lands halfway between the pair (e.g., `16384 -> 24576 -> 32768`). Typing directly in the numeric textboxes snaps the slider thumb to the nearest step while keeping arbitrary typed values intact, and endpoint-reported caps above the current scale top dynamically extend the stepped scale.

* **Implementation details:**
  1. **Create `src/settings/slider-values.js` (registered via `/* split: src/settings/slider-values.js */` and `split-order.txt`):**
     * Implement `build_slider_scale(min_value, max_value)` generating `[min_value, base + base/2, base*2, ...]` up to `max_value` (appending `base + base/2` if it fits and `max_value` if not already exact).
     * Initialize `var context_size_slider_values = build_slider_scale(256, 262144);` and `var max_output_slider_values = build_slider_scale(4, 32768);`.
     * Implement binary-search nearest-neighbor lookup `slider_scale_index(values, value)` and wrappers `context_size_index(value)`, `context_size_value(index)`, `max_output_index(value)`, and `max_output_value(index)`.
     * Implement `raise_context_size_cap(cap)` and `raise_max_output_cap(cap)` to rebuild the scale when `cap` exceeds the current top value, updating the slider's `.max`, `.value`, and `_slide_label` text.
  2. **`src/settings/tabs/samplers.html`:**
     * Update `#max_context_length` `oninput` to sync `#max_context_length_slide.value = context_size_index(this.value);`.
     * Update `#max_context_length_slide` to `min="0" max="20" step="1"` with `oninput` setting `#max_context_length.value = context_size_value(this.value);`, and update min/max labels to `256` and `262144`.
     * Update `#max_length` `oninput` to sync `#max_length_slide.value = max_output_index(this.value);`.
     * Update `#max_length_slide` to `min="0" max="26" step="1"` with `oninput` setting `#max_length.value = max_output_value(this.value);`, and update min/max labels to `4` and `32768`.
  3. **`src/settings/display.js`:**
     * In `display_settings()`, set `#max_context_length.value = localsettings.max_context_length;`, `#max_context_length_slide.value = context_size_index(localsettings.max_context_length);`, `#max_length.value = localsettings.max_length;`, and `#max_length_slide.value = max_output_index(localsettings.max_length);`.
  4. **`src/api/endpoint-selector.js`:**
     * Replace direct `#max_context_length_slide.max` / `_label` assignments in the KoboldAI and KoboldCpp max-context callbacks with `raise_context_size_cap(ep_maxctx);` and `raise_max_output_cap(Math.floor(ep_maxctx/4));`.


### OUTSTANDING TASKS

Implement the following customizations in `LostRuins/lite.koboldai.net` **on top of the existing 2x-stepped slider commit** (`src/settings/slider-values.js` with `raise_context_size_cap`, `context_size_index`, etc.), using the repository's `npm run split` / `npm run join` workflow so `index.html` builds cleanly and stays byte-stable across split/join cycles:

### 0-1. Change slider done in task 0 :
Change default "Context Size" value for the "Context Size" slider to actual max context size - both during initialization and after being updated when connecting to servers (if not done already, maybe covered by other tasks).

### 1. Disable automatic AI Horde startup requests and warnings (while keeping manual AI Horde functional)
* **Goal:** On page load, prevent KoboldAI Lite from automatically pinging AI Horde for performance status or auto-picking default Horde models, eliminating `"Failed to connect to AI Horde Service!"` and `"Failed to fetch models!"` error modals when AI Horde is unreachable. Clicking **Reconnect** or manually choosing **AI Horde** in the endpoint selector must still work normally.
* **Implementation details (`src/app/init.js`):**
  1. Disable the startup Horde default-model autopick block (`if(!loadok && !localflag && selected_models.length==0 && !is_using_custom_ep()) { fetch_horde_models(...); }`, e.g., by guarding it with `false &&`).
  2. Replace the startup `attempt_connect(false);` call with the offline/HTTP-server initialization in Step 3 below so `render_gametext(false)` and `read_url_params_data()` still run.

---

### 2. Default the endpoint selector to "OpenAI Compatible API"
* **Goal:** Make **OpenAI Compatible API** (`value="2"`) the pre-selected provider in the endpoint dropdown and ensure its OpenAI URL/Key/Model UI panel is visible by default when the selector opens.
* **Implementation details:**
  1. **`src/api/endpoint-popup.html`:** Add `selected` to `<option value="2">OpenAI Compatible API</option>` inside `#customapidropdown`.
  2. **`src/app/init.js`:** Call `customapi_dropdown(false);` during startup initialization so the UI switches to the OpenAI panel without triggering an immediate connection.

---

### 3. Auto-connect to `llama-server` only when served over HTTP/HTTPS (not from disk)
* **Goal:** When `index.html` is served over `http:` or `https:` (e.g., via `llama-server --path <dir>`), automatically populate the OpenAI Compatible endpoint URL with `window.location.origin`, connect to it, and fetch its model list. When opened directly from disk (`file://`), stay in `"Offline Mode"` without attempting any connection.
* **Implementation details (`src/app/init.js`):**
  Replace the startup `attempt_connect(false);` call with:
  ```javascript
  customapi_dropdown(false);
  if (window.location.protocol.startsWith("http")) {
      document.getElementById("custom_oai_endpoint").value = window.location.origin;
      connect_custom_endpoint();
      oai_fetch_models();
  } else {
      document.getElementById("connectstatus").innerHTML = "Offline Mode";
      render_gametext(false);
  }
  read_url_params_data();
  ```

---

### 4. Auto-detect `llama-server` context size (`n_ctx`) on connect (using the 2x-step scale helpers)
* **Goal:** When connecting to an OpenAI-compatible endpoint (`epchoice == 2`), query `llama-server`'s `/props` endpoint (at the root URL without `/v1`) to read `default_generation_settings.n_ctx` and automatically update `localsettings.max_context_length`, the `#max_context_length` input, and the `#max_context_length_slide` stepped slider using the existing `raise_context_size_cap` and `context_size_index` helpers. Silently ignore errors if the backend is not `llama-server`.
* **Implementation details (`src/api/endpoint-selector.js`):**
  Inside `connect_custom_endpoint()`, in the `epchoice == 2` success branch right after `document.getElementById("connectstatus").innerHTML = "OpenAI Endpoint";`, add:
  ```javascript
  // Auto-detect context size from llama-server /props if available
  let props_base = desired_oai_ep.replace(/\/v1\/?$/, "");
  fetch(apply_proxy_url(props_base + "/props"), {
      method: 'GET',
      headers: get_oai_header(desired_oai_key)
  })
  .then(r => r.ok ? r.json() : null)
  .then(props => {
      let n_ctx = props?.default_generation_settings?.n_ctx;
      if (n_ctx && n_ctx > 0) {
          raise_context_size_cap(n_ctx);
          localsettings.max_context_length = n_ctx;
          document.getElementById("max_context_length").value = n_ctx;
          document.getElementById("max_context_length_slide").value = context_size_index(n_ctx);
      }
  })
  .catch(() => {});
  ```

---

### 5. Sync Context Size stepped scale cap when opening Settings
* **Goal:** Ensure opening the Settings modal extends the stepped Context Size scale if `localsettings.max_context_length` (e.g. from a loaded session or custom setting) exceeds the current `262144` ceiling, before positioning the slider thumb.
* **Implementation details (`src/settings/display.js`):**
  Inside `display_settings()`, call `raise_context_size_cap(localsettings.max_context_length);` (and `raise_max_output_cap(localsettings.max_length);`) right before assigning `#max_context_length_slide.value` and `#max_length_slide.value`:
  ```javascript
  raise_context_size_cap(localsettings.max_context_length);
  document.getElementById("max_context_length").value = localsettings.max_context_length;
  document.getElementById("max_context_length_slide").value = context_size_index(localsettings.max_context_length);
  raise_max_output_cap(localsettings.max_length);
  document.getElementById("max_length").value = localsettings.max_length;
  document.getElementById("max_length_slide").value = max_output_index(localsettings.max_length);
  ```

---

### 6. Add a dedicated theme CSS variable for slider accent color (no hardcoded `#RGB` in `settings.css`)
* **Goal:** Inspect how KoboldAI Lite defines and applies `--theme_color_*` CSS variables across its built-in color schemes, introduce a dedicated variable (e.g., `--theme_color_slider`) with #00FFFF color (and a sensible fallback), and use `accent-color: var(--theme_color_slider);` in `src/settings/settings.css` (leaving the previous `accent-color: var(--theme_color_input_bg);` commented out with `/* ... */`).

---

### 7. Clarify Chat Mode vs. Instruct Mode behavior in the "Allow continuing AI replies" tooltip
* **Goal:** Update the `?` help tooltip for **Allow continuing AI replies** (`#allow_continue_chat`) in General Settings so it clearly states that this setting applies to **Chat Mode** (whereas **Instruct Mode** already allows continuing incomplete AI replies by default).
* **Implementation details (`src/settings/tabs/general.html`):**
  Around lines 156–160, update the `.helptext` span for `Allow continuing AI replies`:
  ```html
  <div class="settinglabel">
      <div class="justifyleft">Allow continuing AI replies <span class="helpicon">?<span
      class="helptext">In Chat Mode, allows the AI to continue incomplete past responses by extending the previous message when pressing Submit/Generate More with an empty input box (instead of starting a new turn). Instruct Mode already allows continuing incomplete AI replies by default. Not recommended for newbies.</span></span></div>
      <input type="checkbox" title="Continue Bot Replies" id="allow_continue_chat" class="push-right">
  </div>
  ```

---

### 8. Include the active/used LLM model name in default first-time save filenames
* **Goal:** When saving a chat/session for the first time (when `localsettings.last_known_filename` is empty), include the model name displayed in the `"using ..."` status line at the bottom of the screen (`#lastreq1 .color_used_model`, falling back to `selected_models[0].name` if no request has been sent yet) in the generated default filename, sanitized for filesystem safety.
* **Implementation details (`src/storage/save-file.js`):**
  Inside `save_file_button()` (around line 70), replace:
  ```javascript
  const defaultname = `saved_session_${new Date().toLocaleDateString('sv-SE')}.json`;
  ```
  with:
  ```javascript
  let used_model = document.querySelector("#lastreq1 .color_used_model")?.innerText?.trim()
      || selected_models?.[0]?.name?.trim()
      || "";
  let model_suffix = used_model
      ? "_" + used_model.replace(/[^a-zA-Z0-9._-]+/g, "_").replace(/^_+|_+$/g, "")
      : "";
  const defaultname = `saved_session_${new Date().toLocaleDateString('sv-SE')}${model_suffix}.json`;
  ```

---

### 9. Clarify image resolution caps, send-payload impact, and aspect-ratio preservation in Save/Load tooltips

* **Goal:** Update the ? help tooltips for Embed images in save (#save_images) and Embed images in high resolution (#img_allowhd) in src/settings/tabs/advanced.html so users know:
	1. Embedded/uploaded images always preserve their original width-to-height aspect ratio (no cropping or letterboxing).
	2. Embed images in high resolution (img_allowhd, enabled by default) controls the maximum longest-side pixel cap applied immediately upon attachment—affecting both images sent to the AI and images saved to .json files—rather than only affecting saved files.
	3. The exact longest-side pixel limits (VHD_RES_PX when checked vs. NO_HD_RES_PX when unchecked) are stated explicitly in the tooltip.
* **Implementation details:**
	1. Verify exact pixel constants in src/config/defaults.js:
Inspect VHD_RES_PX (currently 960) and NO_HD_RES_PX (defined right next to it in src/config/defaults.js around line 30) so the tooltip displays the exact live constants from the codebase.
	2. Update tooltips in src/settings/tabs/advanced.html (around lines 15–25):
Replace <VHD_RES_PX> and <NO_HD_RES_PX> below with the exact integer values verified from src/config/defaults.js (e.g. 960 and 512):
```
<div class="settinglabel">
	<div class="justifyleft" >Embed images in save <span class="helpicon">?<span
		class="helptext">If enabled, includes embedded images when saving to json file. Uploaded/embedded images always preserve their original width-to-height aspect ratio.</span></span></div>
	<input title="Save Images in File" type="checkbox" id="save_images" class="push-right">
</div>
<div class="settinglabel">
	<div class="justifyleft">Embed images in high resolution <span class="helpicon">?
		<span class="helptext">Preserves original image resolution up to <VHD_RES_PX> px on the longest side (instead of downscaling to <NO_HD_RES_PX> px), keeping exact aspect ratio. Applies to both images sent to the AI and images stored in save files (which makes saves larger). Changing this setting only applies to NEW images.</span>
	</span></div>
		<input title="Save Higher-Res Images" type="checkbox" id="img_allowhd" class="push-right">
</div>
```
• Code verification notes (for commit message / patch comments):
	• src/media/input/upload.js (self_upload_image, lines ~100–119): Computes let imgres = localsettings.img_allowhd ? VHD_RES_PX : NO_HD_RES_PX; at upload/paste time and calls compressImage(origImg, callback, false, imgres, true) with letterboxAspect = false.
	• src/image-gen/generate.js (compressImage, lines ~640–661): Because letterboxAspect is false, wantedWidth and wantedHeight are divided by the identical scale factor (scalef = maxImgDim / maxSize), guaranteeing exact aspect-ratio preservation without cropping or letterbox padding regardless of img_allowhd.
	• src/image-gen/generate.js (lines ~581–600): Stores the resulting newDataUri directly in completed_imgs_meta[metaid].data, which is used for both outbound multimodal API payloads (image_url) and .json save exports.

---

### 10. Add controls to disable client-side character-based context truncation and warn when truncation occurs

* **Goal:** Prevent KoboldAI Lite from silently dropping older messages from the top of the prompt due to conservative character-to-token estimates (which also invalidates backend KV/prefix caches). Add two checkboxes in **Settings -> Misc -> Advanced Settings** right below **Token limit multiplier**:
  1. **Disable client-side context truncation** (`no_client_truncation`, default: `true` / checked) — bypasses client-side character-count trimming by returning `Number.MAX_SAFE_INTEGER` from `getMaxAllowedCharacters()`, allowing backends like `llama-server` to enforce their true tokenizer `n_ctx` limit directly.
  2. **Warn on context truncation** (`warn_context_truncation`, default: `false` / unchecked) — when client-side truncation is active (i.e., `no_client_truncation` is unchecked) and characters are trimmed from the prompt, shows a non-blocking warning popup (`msgbox`) reporting how many characters (~tokens) were dropped from the start of the conversation instead of trimming silently.

---

* **Implementation details:**

  1. **Defaults (`src/config/settings.js`, around line 54 right after `token_count_multiplier`):**
     ```javascript
     no_client_truncation: true,
     warn_context_truncation: false,
     ```

  2. **Settings UI (`src/settings/tabs/advanced.html`, right after the `Token limit multiplier` `.settinglabel` block around line 69):**
     ```html
     <div class="settinglabel">
     	<div class="justifyleft">Disable client-side context truncation <span class="helpicon">?<span
     		class="helptext">Skips KoboldAI Lite's character-count prompt trimming and sends the full conversation to the backend, letting the server's real tokenizer enforce Context Size (recommended for llama-server, which returns a clear error if n_ctx is exceeded instead of silently dropping early messages).</span></span></div>
     	<input title="Disable Client-Side Context Truncation" type="checkbox" id="no_client_truncation" class="push-right">
     </div>
     <div class="settinglabel">
     	<div class="justifyleft">Warn on context truncation <span class="helpicon">?<span
     		class="helptext">When client-side context truncation is active, displays a warning notification whenever older messages are trimmed from the top of the prompt due to context limits.</span></span></div>
     	<input title="Warn on Context Truncation" type="checkbox" id="warn_context_truncation" class="push-right">
     </div>
     ```

  3. **Load settings into UI (`src/settings/display.js`, around line 196 near `token_count_multiplier`):**
     ```javascript
     document.getElementById("no_client_truncation").checked = localsettings.no_client_truncation;
     document.getElementById("warn_context_truncation").checked = localsettings.warn_context_truncation;
     ```

  4. **Save & sanitize settings (`src/settings/apply.js`, around line 106 near `token_count_multiplier` and around line 315 in sanitization):**
     * In `apply_settings()`:
       ```javascript
       localsettings.no_client_truncation = (document.getElementById("no_client_truncation").checked ? true : false);
       localsettings.warn_context_truncation = (document.getElementById("warn_context_truncation").checked ? true : false);
       ```
     * In settings sanitization (`sanitize_settings()`):
       ```javascript
       if (typeof localsettings.no_client_truncation !== "boolean") {
           localsettings.no_client_truncation = defaultsettings.no_client_truncation;
       }
       if (typeof localsettings.warn_context_truncation !== "boolean") {
           localsettings.warn_context_truncation = defaultsettings.warn_context_truncation;
       }
       ```

  5. **Generation & truncation logic (`src/generation/submit.js`):**
     * In `getMaxAllowedCharacters(content, maxctxlen, maxgenamt)` (line ~16):
       ```javascript
       if (localsettings.no_client_truncation) {
           return Number.MAX_SAFE_INTEGER;
       }
       ```
     * Around line 610 (before `truncated_context = substring_to_boundary(truncated_context, max_allowed_characters);`), capture the pre-truncation character length:
       ```javascript
       let pre_trunc_chars = truncated_context.length;
       ```
     * Around line 935 (right after `last_token_budget` is computed, after all `substring_to_boundary(truncated_context, ...)` calls have run):
       ```javascript
       if (!localsettings.no_client_truncation && localsettings.warn_context_truncation && pre_trunc_chars > truncated_context.length) {
           let dropped_chars = pre_trunc_chars - truncated_context.length;
           msgbox(`Context limit reached: ${dropped_chars} characters (~${Math.round(dropped_chars / 4)} tokens) were trimmed from the beginning of the conversation.`);
       }
       ```

---


### 11. Show a configurable alert only when generation stops due to the server `n_ctx` context ceiling

* **Goal:** In OpenAI-compatible mode (`llama-server`), hitting either **Max Output** (`max_tokens`) or the server's total context window (`n_ctx`) returns `"finish_reason": "length"`. Add a configurable checkbox **`Alert when generation stops due to context limit (n_ctx)`** (`alert_on_ctx_limit_stop`, default: `false` / unchecked) under **Settings -> Misc -> Advanced Settings**, and show a non-blocking alert popup **only** when `finish_reason == "length"` is caused by reaching `n_ctx` (not when stopping normally at the user's configured **Max Output** limit).

---

* **How `n_ctx` stop is distinguished from `Max Output` stop:**
  1. **Include `stream_options: { include_usage: true }` on OpenAI Chat-Completions streaming requests** (or read `data.usage` in non-streaming responses) so `llama-server` returns `usage.completion_tokens` and `usage.prompt_tokens` alongside `finish_reason: "length"`.
  2. **Compare `completion_tokens` against the submitted `max_tokens` (`last_submitted_max_tokens`):**
     * If `usage` is available: `completion_tokens < last_submitted_max_tokens` (e.g., `max_tokens` was `50000`, yet generation stopped at `14200` tokens) proves generation was cut short by `n_ctx` rather than reaching `Max Output`.
     * Fallback if a backend omits `usage`: estimate generated tokens (`Math.ceil(gentxt.length / 3.0) < last_submitted_max_tokens * 0.9`) so hitting `Max Output` still does not trigger a false alarm.

---

* **Implementation details:**

  1. **Default (`src/config/settings.js`, right after `warn_context_truncation`):**
     ```javascript
     alert_on_ctx_limit_stop: false,
     ```

  2. **Settings UI (`src/settings/tabs/advanced.html`, right after the `Warn on context truncation` `.settinglabel` block):**
     ```html
     <div class="settinglabel">
     	<div class="justifyleft">Alert when generation stops due to context limit (n_ctx) <span class="helpicon">?<span
     		class="helptext">Displays a notification popup whenever the AI stops generating early because the conversation filled the server's context window (n_ctx), rather than stopping at Max Output.</span></span></div>
     	<input title="Alert on Context Limit Stop" type="checkbox" id="alert_on_ctx_limit_stop" class="push-right">
     </div>
     ```

  3. **Load setting into UI (`src/settings/display.js`, right after `warn_context_truncation`):**
     ```javascript
     document.getElementById("alert_on_ctx_limit_stop").checked = localsettings.alert_on_ctx_limit_stop;
     ```

  4. **Save & sanitize setting (`src/settings/apply.js`):**
     * In `apply_settings()` (right after `warn_context_truncation`):
       ```javascript
       localsettings.alert_on_ctx_limit_stop = (document.getElementById("alert_on_ctx_limit_stop").checked ? true : false);
       ```
     * In `sanitize_settings()`:
       ```javascript
       if (typeof localsettings.alert_on_ctx_limit_stop !== "boolean") {
           localsettings.alert_on_ctx_limit_stop = defaultsettings.alert_on_ctx_limit_stop;
       }
       ```

  5. **Track submitted `max_tokens`, request `usage`, and capture `finish_reason == "length"` (`src/api/openai/requests.js` & `src/config/state.js`):**
     * In `src/config/state.js` (near `var last_stop_reason = "";`):
       ```javascript
       var last_submitted_max_tokens = 0;
       var last_completion_tokens = -1;
       var last_prompt_tokens = -1;
       ```
     * Reset `last_completion_tokens = -1; last_prompt_tokens = -1;` alongside `last_stop_reason = "";` at the start of generation (`src/generation/dispatch.js` / `polling.js`).
     * In `src/api/openai/requests.js`:
       * Store `last_submitted_max_tokens = payload.max_tokens || 0;` when building the OpenAI request payload, and when `payload.stream == true` for Chat-Completions (and `localsettings.alert_on_ctx_limit_stop` is enabled), set `payload.stream_options = { include_usage: true };`.
       * **Non-streaming Chat-Completions (`dch = data.choices[0]` around line 118):**
         ```javascript
         if (dch.finish_reason == "stop") {
             last_stop_reason = "stop";
         } else if (dch.finish_reason == "tool_calls") {
             last_stop_reason = "tool_calls";
         } else if (dch.finish_reason == "length") {
             last_stop_reason = "length";
         }
         if (data.usage) {
             if (typeof data.usage.completion_tokens === "number") last_completion_tokens = data.usage.completion_tokens;
             if (typeof data.usage.prompt_tokens === "number") last_prompt_tokens = data.usage.prompt_tokens;
         }
         ```
       * **Streaming SSE Chat-Completions (`event.data` around line 556):**
         Record `finish_reason == "length"` on `event.data.choices[0]` and capture `event.data.usage` from the final usage chunk:
         ```javascript
         if (event.data.choices && event.data.choices.length > 0) {
             if (event.data.choices[0].finish_reason == "stop") {
                 last_stop_reason = "stop";
             } else if (event.data.choices[0].finish_reason == "tool_calls") {
                 last_stop_reason = "tool_calls";
             } else if (event.data.choices[0].finish_reason == "length") {
                 last_stop_reason = "length";
             }
         }
         if (event.data.usage) {
             if (typeof event.data.usage.completion_tokens === "number") last_completion_tokens = event.data.usage.completion_tokens;
             if (typeof event.data.usage.prompt_tokens === "number") last_prompt_tokens = event.data.usage.prompt_tokens;
         }
         ```

  6. **Trigger alert only for `n_ctx` exhaustion in `src/generation/incoming.js` (at the end of `handle_incoming_text()`):**
     ```javascript
     if (localsettings.alert_on_ctx_limit_stop && last_stop_reason == "length") {
         let hit_n_ctx = false;
         if (last_completion_tokens >= 0 && last_submitted_max_tokens > 0) {
             hit_n_ctx = (last_completion_tokens < last_submitted_max_tokens);
         } else if (last_submitted_max_tokens > 0) {
             hit_n_ctx = (Math.ceil(gentxt.length / 3.0) < last_submitted_max_tokens * 0.9);
         }
         if (hit_n_ctx) {
             let token_info = (last_prompt_tokens >= 0 && last_completion_tokens >= 0)
                 ? ` (${last_prompt_tokens} prompt + ${last_completion_tokens} generated = ${last_prompt_tokens + last_completion_tokens} tokens, while Max Output was ${last_submitted_max_tokens})`
                 : "";
             msgbox(`Generation stopped early because the server's context window (n_ctx) is full${token_info}. Trim earlier messages or start a new session before continuing.`);
         }
     }
     ```
---

### 12. Preserve scroll position when toggling "Allow Editing" and prevent active text selection from being wiped during streaming

* **Goal:** Fix two closely related DOM re-render issues in Classic / Edit mode:
  1. **Preserve scroll position when toggling "Allow Editing" (`toggle_editable()`):** Currently `toggle_editable()` calls `render_gametext(false)` with `force_scroll` defaulting to `true`, which resets `state.following = true` in `handle_autoscroll()` and snaps the viewport to the bottom even when the user had scrolled up to read earlier messages. Save the active scroll containers' `following` flag and scroll position (`scrollTop` / relative scroll ratio) before `render_gametext(false, false)` and restore them immediately afterward (only snapping to bottom if `state.following` was already `true`).
  2. **Do not destroy active text selection (`window.getSelection()`) while streaming:** Currently every incoming SSE token calls `render_gametext()`, overwriting `document.getElementById("gametext").innerHTML` and collapsing any text highlight the user is dragging or copying (`Ctrl+C`)—even in Edit mode or when scrolled up. When streaming is active (`pending_response_id !== ""`) and the user is drag-selecting or has an active non-collapsed selection inside `#gametext`, defer the `#gametext.innerHTML` replacement until the selection is cleared (or generation finishes), flushing immediately on `mouseup` / `selectionchange` once collapsed or when generation completes.

---

* **Implementation details:**

  1. **Preserve scroll state in `toggle_editable()` (`src/editor/edit-mode.js`, around lines 7–26):**
     * Capture the pre-toggle scroll state (`following` and `scrollTop` / scroll ratio) from `autoscrollStates`, pass `force_scroll = false` to `render_gametext(false, false)`, and restore the exact relative scroll position when `following` was `false`:
       ```javascript
       function toggle_editable() {
           const savedScroll = [];
           if (typeof autoscrollStates !== "undefined") {
               for (let [element, state] of autoscrollStates) {
                   if (!element.clientHeight) continue;
                   const maxScroll = Math.max(0, element.scrollHeight - element.clientHeight);
                   savedScroll.push({
                       element,
                       state,
                       following: state.following,
                       scrollTop: element.scrollTop,
                       ratio: maxScroll > 0 ? (element.scrollTop / maxScroll) : 0
                   });
               }
           }

           if (gametext_arr.length == 0)
           {
               if (selected_models.length > 0 || selected_workers.length > 0)
               {
                   if (document.getElementById("allowediting").checked)
                   {
                       //allow forced edit mode
                       gametext_arr.push("");
                   }
               } else {
                   document.getElementById("allowediting").checked = false;
               }
           }else{
               if (gametext_arr.length == 1 && gametext_arr[0]=="")
               {
                   gametext_arr.pop();
               }
           }

           render_gametext(false, false);

           if (savedScroll.length > 0) {
               requestAnimationFrame(() => {
                   for (let item of savedScroll) {
                       item.state.following = item.following;
                       if (!item.following) {
                           const newMax = Math.max(0, item.element.scrollHeight - item.element.clientHeight);
                           const targetTop = newMax > 0 ? Math.round(item.ratio * newMax) : 0;
                           item.state.lastScrollTop = targetTop;
                           item.element.scrollTop = targetTop;
                       }
                   }
               });
           }
       }
       ```

  2. **Defer `#gametext.innerHTML` overwrite while the user has an active text selection during streaming (`src/ui/gametext/render.js`, around line 271):**
     * Track pointer-drag selection and active `window.getSelection()` inside `#gametext`:
       ```javascript
       let deferred_gametext_render = false;
       let gametext_pointer_selecting = false;
       let gametext_selection_hooks_attached = false;

       function ensure_gametext_selection_hooks() {
           if (gametext_selection_hooks_attached) return;
           const gt = document.getElementById("gametext");
           if (!gt) return;
           gametext_selection_hooks_attached = true;

           gt.addEventListener("mousedown", () => {
               gametext_pointer_selecting = true;
           }, { passive: true });

           window.addEventListener("mouseup", () => {
               if (!gametext_pointer_selecting) return;
               gametext_pointer_selecting = false;
               if (deferred_gametext_render && !has_active_gametext_selection()) {
                   deferred_gametext_render = false;
                   render_gametext(false, false);
               }
           }, { passive: true });

           document.addEventListener("selectionchange", () => {
               if (deferred_gametext_render && !gametext_pointer_selecting && !has_active_gametext_selection()) {
                   deferred_gametext_render = false;
                   render_gametext(false, false);
               }
           });
       }

       function has_active_gametext_selection() {
           if (gametext_pointer_selecting) return true;
           const sel = window.getSelection();
           if (!sel || sel.isCollapsed || sel.rangeCount === 0) return false;
           const gt = document.getElementById("gametext");
           if (!gt) return false;
           const range = sel.getRangeAt(0);
           return gt.contains(range.commonAncestorContainer) || gt.contains(sel.anchorNode);
       }
       ```
     * In `render_gametext()` where `#gametext.innerHTML` is updated (line ~271):
       * Call `ensure_gametext_selection_hooks();`.
       * If `pending_response_id !== ""` (actively streaming) **and** `has_active_gametext_selection()` is `true`, set `deferred_gametext_render = true` and skip overwriting `document.getElementById("gametext").innerHTML` for this tick so the existing DOM text nodes and selection remain intact.
       * When `pending_response_id === ""` (generation completed or idle) or `has_active_gametext_selection()` is `false`, set `deferred_gametext_render = false` and update `document.getElementById("gametext").innerHTML = render_classic_ui(inEditMode);` normally.

---

### 13. Map EOS token ban (`Auto` / `Ban`) to `llama-server`'s `ignore_eos: true` on OpenAI-compatible endpoints

* **Goal:** Make KoboldAI Lite's **EOS token ban** setting (`localsettings.eos_ban_mode`, under **Settings -> Misc -> Advanced Settings**) work with `llama-server` over OpenAI-compatible endpoints (`custom_oai_key != ""`). Currently, `determine_if_ban_eos(input_was_empty)` only populates Kobold's `use_default_badwordsids` parameter (which `llama-server` ignores). When `eos_ban_mode` is **Auto (`0`)** or **Ban (`2`)** and `determine_if_ban_eos(input_was_empty)` returns `true` (for example, when **Ban** is selected or when **Auto** detects an empty-input continuation right after a 0-token reply), include `"ignore_eos": true` in `oai_payload` on non-strict/custom endpoints—while leaving **Unban (`1`)** and **Bypass (`3`)** untouched so `llama-server` uses its default EOS behavior.

---

* **Implementation details (`src/generation/dispatch.js`):**

  1. **Add `ignore_eos` mapping inside `else if (custom_oai_key != "")` (around line 127, right after `Object.assign(oai_payload, localsettings.custom_sampler_fields);`):**
     ```javascript
     if (
         localsettings.eos_ban_mode != 3 &&
         determine_if_ban_eos(input_was_empty) &&
         !targetep.toLowerCase().includes("api.openai.com") &&
         !targetep.toLowerCase().includes("api.anthropic.com") &&
         !targetep.toLowerCase().includes("googleapis.com")
     ) {
         oai_payload.ignore_eos = true;
     }
     ```
     * **Behavior across all 4 `eos_ban_mode` dropdown options:**
       * **`0` (Auto):** Sends `"ignore_eos": true` automatically when clicking **Generate More** (`input_was_empty == true`) immediately after a 0-token/empty reply (`last_reply_was_empty == true`), and omits it on normal turns.
       * **`1` (Unban):** `determine_if_ban_eos` returns `false`; `ignore_eos` is omitted so EOS is allowed.
       * **`2` (Ban):** `determine_if_ban_eos` returns `true`; always sends `"ignore_eos": true` so `llama-server` ignores EOS until **Max Output** or a stop sequence.
       * **`3` (Bypass):** Explicitly skipped (`eos_ban_mode != 3`), sending neither `ignore_eos` nor `use_default_badwordsids` so `llama-server` falls back strictly to its own CLI/server configuration.
     * **Compatibility note:** Leaves native KoboldCpp (`src/api/kobold/requests.js`) completely unchanged and avoids sending non-standard fields to strict cloud endpoints (`api.openai.com`, `api.anthropic.com`, `googleapis.com`).

---

### 14. Automatically convert existing instruct placeholders to raw tags when enabling "Use raw instruct tags" (and update its tooltip)

* **Goal:** When the user enables **Use raw instruct tags** (`raw_instruct_tags` transitions from `false` -> `true` in **Settings -> Misc -> Advanced Settings**), automatically convert any existing internal instruct placeholders (`\n{{[INPUT]}}\n`, `\n{{[OUTPUT]}}\n`, `\n{{[SYSTEM]}}\n`, and their `_END` variants) across `gametext_arr` (and `undisplayed_editing_text` if present) into the currently selected Instruct preset's literal raw tag strings (`get_instruct_starttag(false)`, `get_instruct_endtag(false)`, `get_instruct_systag(false)`, etc.), and re-render the chat so all turns become uniform raw tags immediately. Update the `?` help tooltip for **Use raw instruct tags** to document this automatic forward conversion.

---

* **Implementation details:**

  1. **Update tooltip in `src/settings/tabs/advanced.html` (around lines 92–96):**
     ```html
     <div class="settinglabel">
     	<div class="justifyleft">Use raw instruct tags <span class="helpicon">?<span
     		class="helptext">Does not insert abstract instruct placeholders ({{[INPUT]}}/{{[OUTPUT]}}), writing literal raw instruct tags instead. Enabling this option automatically converts any existing placeholders in the current session into the active preset's raw tags (one-way conversion; disabling later only affects new turns).</span></span></div>
     	<input title="Raw Instruct Tags" type="checkbox" id="raw_instruct_tags" class="push-right">
     </div>
     ```

  2. **Add forward-conversion helper in `src/config/instruct-placeholders.js` (right after line 12):**
     ```javascript
     function convert_placeholders_to_raw_instruct_tags() {
         const pairs = [
             [instructstartplaceholder, get_instruct_starttag(false)],
             [instructendplaceholder, get_instruct_endtag(false)],
             [instructsysplaceholder, get_instruct_systag(false)],
             [instructstartplaceholder_end, get_instruct_starttag_end(false)],
             [instructendplaceholder_end, get_instruct_endtag_end(false)],
             [instructsysplaceholder_end, get_instruct_systag_end(false)],
             [instructstartplaceholder.trim(), get_instruct_starttag(false)],
             [instructendplaceholder.trim(), get_instruct_endtag(false)],
             [instructsysplaceholder.trim(), get_instruct_systag(false)],
             [instructstartplaceholder_end.trim(), get_instruct_starttag_end(false)],
             [instructendplaceholder_end.trim(), get_instruct_endtag_end(false)],
             [instructsysplaceholder_end.trim(), get_instruct_systag_end(false)]
         ];
         const replaceAllInStr = (str) => {
             if (typeof str !== "string" || str === "") return str;
             let out = str;
             for (let [ph, raw] of pairs) {
                 if (out.includes(ph)) {
                     out = replaceAll(out, ph, raw);
                 }
             }
             return out;
         };
         let changed = false;
         if (Array.isArray(gametext_arr)) {
             for (let i = 0; i < gametext_arr.length; i++) {
                 let updated = replaceAllInStr(gametext_arr[i]);
                 if (updated !== gametext_arr[i]) {
                     gametext_arr[i] = updated;
                     changed = true;
                 }
             }
         }
         if (typeof undisplayed_editing_text === "string" && undisplayed_editing_text !== "") {
             let updatedUndisplayed = replaceAllInStr(undisplayed_editing_text);
             if (updatedUndisplayed !== undisplayed_editing_text) {
                 undisplayed_editing_text = updatedUndisplayed;
                 changed = true;
             }
         }
         return changed;
     }
     ```

  3. **Trigger forward conversion when `raw_instruct_tags` turns ON in `src/settings/apply.js` (around line 31):**
     ```javascript
     let was_raw_instruct_tags = !!localsettings.raw_instruct_tags;
     localsettings.raw_instruct_tags = (document.getElementById("raw_instruct_tags").checked ? true : false);
     if (!was_raw_instruct_tags && localsettings.raw_instruct_tags) {
         if (convert_placeholders_to_raw_instruct_tags()) {
             render_gametext(true, false);
         }
     }
     ```
     *(Note: Passing `force_scroll = false` to `render_gametext(true, false)` saves the converted `gametext_arr` to session storage without snapping the user's scroll position to the bottom.)*

---

### 15. Add an optional setting to convert raw instruct tags back into abstract placeholders when disabling "Use raw instruct tags"

* **Goal:** Complement Task 14's automatic forward conversion (`placeholders -> raw tags` when enabling `raw_instruct_tags`) with an opt-in reverse conversion (`raw tags -> placeholders` when disabling `raw_instruct_tags`).

* **Requirements & Design Discretion:**
  1. **New Setting & UI Placement:**
     * Add a boolean setting `revert_raw_instruct_tags` (default: `false` / unchecked) to `defaultsettings` / `localsettings`, wired through UI display (`display.js`), persistence/sanitization (`apply.js`), and `.json` save import (`load_settings()`).
     * Place its checkbox right below **Use raw instruct tags** in **Settings -> Misc -> Advanced Settings** (`src/settings/tabs/advanced.html`)—for example, labeled **`Convert raw tags back to placeholders on disable`**—with a `?` help tooltip explaining that enabling this attempts to replace literal instruct tags matching the active preset back into abstract placeholders (`{{[INPUT]}}`, `{{[OUTPUT]}}`, `{{[SYSTEM]}}`, and `_END` variants) when **Use raw instruct tags** is turned off, and warning that tags from other presets or colliding/empty delimiters may not round-trip identically.
  2. **Conversion Behavior (`raw_instruct_tags` transitioning `true -> false` while `revert_raw_instruct_tags` is `true`):**
     * Inspect `gametext_arr` (and `undisplayed_editing_text` if non-empty) and replace literal tag strings from the currently selected Instruct preset (`get_instruct_starttag(false)`, `get_instruct_endtag(false)`, `get_instruct_systag(false)`, and their `_end` counterparts when `separate_end_tags` is active) with the corresponding internal placeholder constants (`instructstartplaceholder`, `instructendplaceholder`, `instructsysplaceholder`, etc.).
     * **Collision & edge-case safety:**
       * Skip any tag whose string is empty or whitespace-only so arbitrary text is never corrupted.
       * Sort replacement pairs by literal tag length descending so longer delimiters (such as `_end` tags or longer prefix-sharing tags) are matched before shorter substrings.
       * Handle tags that share identical strings gracefully (choose a deterministic mapping, e.g., prioritizing standard start/end/system roles cleanly without double-replacing already inserted placeholders).
     * If any entries changed, call `render_gametext(true, false)` to persist and re-render without resetting the user's scroll position.


---

### 16. Change some defaults
GUI / Viewport width -> Unlock
Trim sentences -> Off
Token limit multiplier -> 1.5 (add 1.4 and 1.5 to dropdown)

---

### Verification
For new GUI options (e.g. checkboxes), verify load_settings() / save-file import preserves no_client_truncation and warn_context_truncation and falls back to default_settings when absent in older saves.

After applying all edits in `split/index/src/`, run `npm run join`, verify that `index.html` builds with zero errors, and confirm that running `npm run split` followed by `npm run join` produces byte-identical output.


