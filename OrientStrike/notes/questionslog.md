# Questions & Concepts Log

Condensed reference of non-obvious Rust & Macroquad concepts introduced in the codebase, explained via Python analogies.

---

### 1. `#[macroquad::main(window_conf)]` and `async fn main()`
- **Context**: `src/main.rs` (`next_frame().await` inside `loop`)
- **Concept**: Why is a single-threaded 2D game loop written as an `async` function?
- **Python Comparison**: Similar to a Python `asyncio` coroutine (`async def main(): while True: ... await next_frame()`). Rather than spawning OS threads, Rust compiles `async fn` into a state machine that pauses at `.await` and yields control back to the OS/browser window event loop until the next VSync frame.
- **Status**: Needs revisiting / Unconfirmed

### 2. `Option<Vec2>`, `.map()`, and `try_normalize()` for Click Aiming
- **Context**: `src/input.rs`, `src/game.rs` (`aim_click_screen.map(...)`), `src/player.rs` (`Player::update`)
- **Concept**: Transforming optional mouse clicks from screen to world space and guarding against zero-length aim vectors at compile time.
- **Python Comparison**: `opt.map(|s| to_world(s))` is Rust's concise equivalent of `to_world(s) if s is not None else None`. Then `(target - self.pos).try_normalize()` returns `Option<Vec2>` (`None` if you click directly on `self.pos`), avoiding `NaN` / `ZeroDivisionError` without a manual `if dist > 0:` check.
- **Status**: Needs revisiting / Unconfirmed

### 3. Cheap `.clone()` on GPU `RenderTarget` Handles
- **Context**: `src/camera.rs` (`render_target: Some(self.render_target.clone())` in `to_world_camera`)
- **Concept**: Does `.clone()` copy the `640×360` framebuffer every frame?
- **Python Comparison**: No — `RenderTarget` wraps small GPU texture/pass IDs (reference-counted handles), so `.clone()` is like copying a lightweight Python wrapper object holding an integer OpenGL texture ID, *not* `numpy_array.copy()` of the pixel buffer.
- **Status**: Needs revisiting / Unconfirmed

### 4. Unsuffixed Float Literals (`{float}`) and Method Lookup (`E0689`)
- **Context**: `src/player.rs` (`let stride: f32 = ...; stride.max(0.0)`)
- **Concept**: Why `let x = 1.0; x.max(0.0)` fails without a type annotation (`f32` or `1.0_f32`), even if `x` is added to an `f32` on a later line.
- **Python Comparison**: Python has a single `float` type (`f64`). Rust has both `f32` and `f64`, so `1.0` starts as an undecided `{float}` placeholder; Rust must know the concrete type *at the point a method like `.max()` is called* rather than inferring it backward from later expressions.
- **Status**: Needs revisiting / Unconfirmed

### 5. `bool::then_some(val)` vs `bool::then(|| ...)`
- **Context**: `src/input.rs` (`is_mouse_button_down(MouseButton::Left).then_some(mouse_screen_pos)`)
- **Concept**: Converting a boolean condition directly into an `Option<T>`.
- **Python Comparison**: Equivalent to `mouse_screen_pos if is_down else None`, except notice eager vs. lazy evaluation: `then_some(val)` evaluates `val` eagerly (fine for a cheap `Copy` struct like `Vec2`), whereas `cond.then(|| expensive_call())` takes a closure so it short-circuits like Python's ternary expression.
- **Status**: Needs revisiting / Unconfirmed

### 6. In-Place Update + Filtering with `Vec::retain_mut`
- **Context**: `src/particles.rs` (`self.particles.retain_mut(|p| { ... })`)
- **Concept**: Updating hundreds of particles and removing expired ones in one pass without heap allocations.
- **Python Comparison**: In Python you typically allocate a new list comprehension (`particles = [p for p in particles if p.step(dt)]`) because mutating a `list` while iterating over it skips elements. Rust's `retain_mut` gives a mutable `&mut Particle` reference to each item and shifts survivors in-place inside the existing `Vec` buffer (`O(n)`, zero allocations).
- **Status**: Needs revisiting / Unconfirmed

### 7. Data-Carrying `enum` State Machines & `matches!`
- **Context**: `src/player.rs` (`enum MegaState { Inactive, Gathering { elapsed }, CocoonSphere { elapsed }, Active { remaining, ... } }`)
- **Concept**: Each enum variant owns its own distinct fields, and `matches!(state, MegaState::Gathering { .. } | ...)` tests variants concisely.
- **Python Comparison**: Unlike Python's `enum.Enum` (constant tags only), a Rust `enum` is like a tagged union of `dataclass`es (`Inactive | Gathering | CocoonSphere | Active`) stored inline on the stack. Fields like `step_dist_accum` physically cannot exist unless the state is `Active`, preventing stale timer/flag bugs, and `matches!(x, Pat)` works like `isinstance(x, (Gathering, CocoonSphere))`.
- **Status**: Needs revisiting / Unconfirmed


---

## Lua 5.1 / LÖVE 11.4 Migration Notes

### 8. `require()` Caching & Flat Prototype Tables (`__index`)
- **Context**: `src/player.lua`, `src/camera.lua`, `src/game.lua` (`setmetatable(self, Player)` with `Player.__index = Player`)
- **Concept**: How separate Lua files share modules without globals, and how `obj:method()` works without deep class hierarchies.
- **Python Comparison**: `require("src.player")` caches the returned table in `package.loaded`, just like Python's `import` caches a module in `sys.modules`. Setting `Player.__index = Player` tells Lua: "if a key isn't on the instance table `self`, look it up on `Player`", mirroring how Python falls back from `self.__dict__` to `Player.__dict__`, while `player:update(dt)` is syntactic sugar for `player.update(player, dt)` (explicit `self`).
- **Status**: Needs revisiting / Unconfirmed

### 9. World-Space Trails with `ParticleSystem:moveTo` vs `love.graphics.draw(ps, x, y)`
- **Context**: `src/particles.lua` (`self.aura_behind_ps:moveTo(emit_x, emit_y)` + `love.graphics.draw(ps, 0, 0)`)
- **Concept**: Keeping emitted aura streaks and dash sparks anchored in the arena rather than sliding rigidly with the player.
- **Python Comparison**: Think of `draw(ps, x, y)` as adding a global `(x, y)` offset to *every* particle in the list at render time—moving the whole cloud when the player walks. Instead, calling `ps:moveTo(emit_x, emit_y)` updates only the spawn cursor (interpolating smoothly across fast dashes) while storing each particle's world `(x, y)`, so `draw(ps, 0, 0)` leaves trails behind naturally.
- **Status**: Needs revisiting / Unconfirmed

### 10. Strict Weak Ordering in `table.sort` vs Python's `Timsort`
- **Context**: `src/game.lua` (`compare_depth` using `a.sort_id < b.sort_id` when `ay == by`)
- **Concept**: Why Y-sorting obstacles and the player needs an explicit deterministic tie-breaker in Lua.
- **Python Comparison**: Python's `list.sort(key=lambda x: x.sort_y)` uses **Timsort**, which is *stable* (equal-Y items keep their original order automatically). Lua's `table.sort(list, cmp)` uses an *unstable* quicksort where `cmp(a, b)` must act strictly like `<` (`cmp(a, a)` must always be `false`). Using `sort_id` as a tie-breaker prevents depth-flickering when the player stands at the exact same ground `Y` as a wall base.
- **Status**: Needs revisiting / Unconfirmed
