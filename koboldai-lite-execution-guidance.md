# High-Autonomy Execution Guidance: KoboldAI Lite Customizations (One Commit per Task in `split/`)

You are working in a fork of `LostRuins/lite.koboldai.net` on top of an existing commit that implemented **Task 0** (2x-doubling stepped sliders in `src/settings/slider-values.js`).
Draft implementation for **Task 0** is in `task0_slider_change_commit.txt` (against index.html), it been tested in offline mode only, there might be bugs - check it. It is too to be added as new (1st) commit as edits of `split` tree (propoosed workflow is to apply this commit to index.html, only then index.html unpacked with `npm run split` for further commits).

## Objectives & Constraints

Implement the tasks listed below, preferably in sequential order (**Task 0** through **Task 15**), creating **one atomic Git commit per task**.
If you find that some tasks contradict each other in goals, or technical implementation not possible for full set together, use you judgement to impletement largest number of tasks in best of ways, none have priority over the other.=--

1. **Source of Truth & Git Workflow:**
   * Make all source changes in the unpacked modular tree under `split/index/src/` (and `split/index/split-order.txt` if creating any new file). If `split/` is missing or out of sync with `index.html`, run `npm run split` first.
   * Because `split/` is listed in `.gitignore` upstream, stage each task's changes explicitly with `git add -f split/` and commit before starting the next task:
     `git commit -m "Task <N>: <short summary>"`
   * Keep `index.html` untouched during individual task commits; rebuild it once at the end.

s2. **Engineering Discretion & Invariants:**
   * Treat any code snippets in the task descriptions as reference designs rather than rigid mandates—inspect the surrounding codebase (`split/index/src/`) and choose the cleanest, most idiomatic implementation that satisfies each task's intent.
   * **Settings lifecycle:** Any new setting added to `defaultsettings` / `localsettings` must integrate cleanly across UI rendering (`display.js`), persistence/type-sanitization (`apply.js`), and backward-compatible `.json` session import (`load_settings()`), falling back to its default when absent in older saves.
   * **Backend isolation:** Ensure OpenAI-compatible / `llama-server` enhancements do not alter native KoboldCpp (`src/api/kobold/`), manual AI Horde selection, or strict third-party cloud APIs (`api.openai.com`, `api.anthropic.com`, `googleapis.com`).
   * **Code style:** Match existing vanilla JS conventions with zero external dependencies.

3. **Final Build & Round-Trip Verification:**
   * After all task commits are complete, run `npm run join` to regenerate `index.html`.
   * Verify that `npm run split` followed by `npm run join` produces byte-identical output on `index.html` and zero unexpected drift in `split/`.
   * Commit the rebuilt bundle separately:
     `git commit -m "Build: regenerate index.html via npm run join"`

---

## Task Specifications (Preferably Execute Sequentially, One Commit per Task)
Attached file : `koboldai-lite-improvements-and-customizations.md`

Quote from https://github.com/LostRuins/lite.koboldai.net/tree/main/utils :
"""
Note for contributors:

    This tool is intended to help segment the HTML file for easier editing during development. However, any pull requests MUST be submitted in the original single HTML file format.

To run them:

    Run `npm install` to install the html-lexer dependency (which itself is dependency free)
    Run `npm run split` or `npm run split index.html` to generate the split files from the monolithic HTML
    The split files are placed in directory split (subdirectory index for index.html) and are untracked
    Run `npm run join` or `npm run join index.html` to turn the split files back into the monolithic HTML, replacing the original file
"""
