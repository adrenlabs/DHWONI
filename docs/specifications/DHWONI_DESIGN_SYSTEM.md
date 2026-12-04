# Dhwoni Design System — Hardware-Inspired Interface

**Document status:** Draft for owner review  
**Visual reference:** Owner-provided Tactile UI examples, Uiverse switch examples and power-switch animation, plus real audio hardware conventions.  
**Implementation target:** Flutter/Dart, original Dhwoni components.

## 1. Design intent

Dhwoni should feel like a high-quality, carefully engineered audio instrument and post-production console—not a generic mobile dashboard and not a desktop DAW compressed onto a phone.

The interface should combine:

- The tactile material language shown in the owner's Tactile UI references.
- The geometry, labelling, scale markings and interaction conventions of real audio consoles, preamps, equalizers, compressors and field recorders.
- Clear mobile information hierarchy and reliable touch interaction.
- A dark graphite default finish with restrained functional illumination.

The reference sites are visual inspiration, not permission to copy paid components, proprietary source, branding or exact product layouts. Dhwoni components must be independently implemented and documented.

## 2. Non-negotiable visual quality rules

The following are release-blocking design constraints:

1. **No cheap AI-generated UI artwork.** Do not use generated illustrations, fake console photos, random pseudo-hardware or generic AI interface images as controls or backgrounds.
2. **No flat placeholder controls.** A knob, fader, switch or button must have convincing physical depth, material response, clear state and precise geometry.
3. **Geometric precision.** Use intentional dimensions, concentric circles, consistent radii, aligned axes, regular tick spacing, calibrated scale marks and correct proportions. No arbitrary or wobbly shapes.
4. **Believable lighting.** Choose one material/light model per component. Highlights, contact shadows and recess shadows must agree with the direction and depth of the surface. Avoid unrelated gradients and diffuse glow used as a substitute for geometry.
5. **Material consistency.** Define surface, edge, inset, cap, indicator and fastener treatments once and reuse them.
6. **Audio-hardware authenticity.** Controls must behave like audio equipment controls, not merely resemble them. Gain, pan, frequency, Q, threshold, ratio, attack, release, wet/dry and routing states need audio-appropriate scales and labels.
7. **State must be unmistakable.** OFF, ON, bypassed, selected, armed, recording, warning, clipping, disabled and unavailable need distinguishable states; color cannot be the only signal.
8. **Touch usability is mandatory.** Small visible controls may use a larger invisible hit target. Precision gestures must not make adjacent controls difficult to operate.
9. **Performance is part of realism.** No expensive blur/shadow repaint loop that causes dropped frames or audio instability. UI animation must never block the audio callback.
10. **No visual-only feature claims.** If a physical-looking switch is not connected to a real application/engine state, it must not appear as an active control.

## 3. Existing design baseline and required evolution

Current source tokens are in `app/lib/theme/tokens.dart`:

| Token | Current value |
|---|---|
| Background | `#121417` |
| Surface | `#1E2229` |
| Steel | `#282D37` |
| Graphite | `#363D49` |
| Primary blue | `#3B82F6` |
| Cyan | `#06B6D4` |
| Emerald | `#10B981` |
| Amber | `#F59E0B` |
| Crimson | `#EF4444` |
| Primary text | `#E2E8F0` |
| Secondary text | `#94A3B8` |

These colors remain the semantic starting point. Surface treatment must be upgraded: current tokens specify no shadows and the widgets rely heavily on flat rectangles and borders. The new system introduces controlled depth, bevel and inset tokens while keeping functional color accents restrained.

Current fonts: Inter Tight, Space Grotesk and IBM Plex Mono. Retain these unless a measured readability problem justifies a reviewed change. Use the mono family for values, timecode, calibration and scale labels—not all body text.

## 4. Material system

Define reusable material recipes rather than styling every widget ad hoc.

### 4.1 Graphite polymer (default chassis)

- Deep neutral body with subtle tonal variation.
- Fine edge separation and soft contact shadow.
- Recessed control wells with darker inner wall and restrained upper edge highlight.
- Avoid noisy texture or fake scratches. Texture must be subtle and deterministic if used.

### 4.2 Anodized aluminium (optional finish)

- Neutral machined metal body, light-catching edges and controlled brushed direction.
- Stronger contrast between face, sidewall and inset.
- Do not use a generic silver gradient; material response must be consistent across components.

### 4.3 Black polymer / rubber

- Used for fader caps, knobs, rocker caps and keycaps.
- Slightly rounded physical edge, top-face highlight and contact shadow.
- Raised grip/knurl details are allowed only when they remain legible at phone scale.

### 4.4 LEDs and illumination

- Red: inactive/fault/stop states only where semantically appropriate.
- Green: active/ready/recording only where semantics are unambiguous.
- Amber: warning, hold, threshold or caution.
- Blue/cyan: selection, focus or active navigation; not a universal ON color.
- Meter color ramps must be tied to documented levels/thresholds.
- Glow is local to the light source and must never wash out nearby labels.

## 5. Geometry, density and responsive rules

- Use a documented spacing grid based on 4 logical pixels.
- Use stable component dimensions and shared corner-radius tokens.
- Maintain consistent horizontal/vertical alignment and baseline rhythm.
- Do not shrink labels to fit dense layouts; reflow, abbreviate with a legend, or expose a detail view.
- Standard interactive hit target: aim for at least 44–48 logical pixels in each dimension where the layout permits. If the visual knob/button is smaller, its hit region must remain generous and must not overlap neighboring controls.
- Use readable text sizes: body copy normally 14–16 logical pixels; secondary labels normally 12–14; calibration micro-labels may be smaller only when they remain legible at normal phone viewing distance and have an accessible detail/readout.
- Support portrait and landscape phone layouts. Landscape may expose more channels and larger timeline area; portrait should prioritize one focused task at a time.
- Support larger Android tablets through adaptive layouts, not arbitrary scaling.
- Test at narrow, typical and large Android logical widths, and with system font scaling enabled.
- Never use fixed widths that make core controls clipped on common phone widths. The current 76 px mixer strip and 96 px plugin track rail are prototype dimensions, not design standards.

## 6. Core component specifications

Each component must expose value/state, enabled/disabled state, focus/pressed feedback, accessibility label, haptics policy (where appropriate), animation behavior and test IDs.

### 6.1 Hardware Power Switch

Reference: owner-provided Uiverse-style horizontal switch and supplied power-symbol animation.

- Rectangular recessed housing with consistent edge geometry.
- Sliding physical plate with clear OFF/ON detents.
- OFF: red status LED; ON: green status LED, if that color mapping matches the control's semantics.
- Mechanical slide transition with eased movement and a short state-settle phase.
- Local LED bloom only; no broad glow.
- A power-symbol variant may be used for global engine/module activation, but must remain distinct from channel mute/bypass.
- Must use an actual boolean/enum state from the controller/engine. No decorative checkbox detached from state.

### 6.2 Rocker / rectangular toggle

- Recessed switch frame, raised/inset cap and physical end stops.
- Clear two-state position and indicator.
- Used for mute, solo mode, loop, effect bypass and other binary features only when the control semantics are appropriate.
- Provide a label beside or above the control; never rely on LED color alone.

### 6.3 Rotary knob / encoder

- Circular face, defined axis, pointer or index mark, calibrated ring and detent where relevant.
- Knob motion maps to parameter scale; use linear/logarithmic mapping appropriate to the parameter.
- Show exact current value and unit nearby or on focus.
- Support drag, fine adjustment gesture, double-tap reset (where safe), and numeric entry.
- Center detent for pan/balance; stepped detents for discrete controls; smooth rotation for continuous parameters.
- Optional LED arc/ring must accurately represent current value.

### 6.4 Linear fader

- Recessed rail with calibrated scale and a raised cap with visible grip/edge.
- Correct taper/scale: gain faders use dB mapping, not a visually linear percentage scale.
- Show value in dB and provide direct numeric editing.
- Support touch drag, tap-to-position and fine adjustment.
- Fader position, readout, engine gain and automation state must remain synchronized.
- Do not call a UI fader “motorized” unless the hardware is motorized; visual animation may represent a remote value update without claiming physical motor hardware.

### 6.5 Push button / illuminated key

- Raised or recessed physical button body, clear face label/icon, pressed travel and latched/unlatched state.
- Momentary actions (play, stop, audition) must not look like persistent toggles.
- Latched actions (mute, solo, bypass, arm) must remain visibly latched.
- Use a non-color state cue such as position, inset, border or text change in addition to illumination.

### 6.6 Metering

- Provide peak and RMS as separate concepts where useful.
- Calibrated scale and numeric readout.
- Peak hold and clip latch with user reset.
- Meter ballistics and smoothing should be intentional and tested; UI polling rate must not be mistaken for audio measurement rate.
- Loudness (LUFS) must be clearly labelled and measured over the appropriate time window; it is not interchangeable with sample peak.

### 6.7 Numeric display and selectors

- Tabular monospaced figures for time, dB, Hz, ms, LUFS and sample rate.
- Unit always visible.
- Segmented selectors should have a clear selected segment, tactile frame and adequate hit target.
- Exact value entry must be possible for precision parameters.

### 6.8 Jog wheel / timeline scrub

- Concentric geometry, clear playhead/position marker and controlled friction-like animation.
- Supports coarse/fine scrub modes and a clear return to normal touch selection.
- Must not steal ordinary timeline scroll gestures unexpectedly.

## 7. Workspace layout rules

### EDIT

- The timeline is the dominant area, with a stable track header rail and horizontally scrollable timeline.
- Time ruler and playhead stay legible.
- Track headers expose name, type, color, mute, solo and arm with consistent controls.
- Clip waveforms are drawn from actual peak data; mono/stereo and missing media are visually distinct.
- Inspector should be contextual and expandable; avoid permanently stealing too much width on a narrow phone.
- Edit tools should have clear selected states and large enough touch targets.

### MIX

- Channel strips are grouped into a coherent console surface.
- On phones, prioritize one or two detailed channel strips or a focused selected-channel panel plus a compact overview; do not render many 76 px strips with tiny labels.
- Faders must have usable travel, visible calibrated scales and current numeric values.
- Pan and insert controls must be visible and touchable without crowding.
- Master section must be easy to locate and visually distinct.

### FX

- Effect chain order is explicit.
- Selected effect editor uses appropriate knob/fader/control types and a useful parameter layout.
- EQ includes a precise response curve and band controls.
- Compressor includes threshold, ratio, attack, release, knee/makeup as applicable, plus real gain-reduction metering.
- Processing state and bypass state are visually distinct.

### MEDIA

- Import action is prominent.
- Assets have useful names, duration, format, sample rate and channel metadata.
- Preview and placement actions are obvious.
- Empty state explains how to import; it must never imply that manually copying to an internal folder is the intended user workflow.

### SET

- Use grouped settings sections with clear labels and editable controls.
- Separate project format from actual hardware device rate/buffer.
- Clearly indicate requested versus granted audio device settings.
- Render/export must be a complete workflow, not a single button buried in a project-info panel.

## 8. Motion language

- Power switch: mechanical slide between hard end positions; state change and LED transition synchronized.
- Rocker toggle: short pivot/translation with a clear settle.
- Push button: small physical travel and spring return for momentary actions; persistent displacement for latched actions.
- Rotary control: continuous angular response with no pointer discontinuity at wraparound.
- Fader: direct finger tracking with minimal lag; no artificial inertia that harms precision.
- Panels: restrained transitions, no ornamental animation.
- Respect Android reduced-animation/accessibility settings where available.
- Do not animate a value independently from its actual data model.

## 9. Implementation standard

- Implement the system in Flutter/Dart using reusable widgets and `CustomPainter`/`Canvas` for precision geometry, plus controlled animation for mechanical movement.
- Use `GestureDetector`/recognizers with explicit gesture arbitration; provide accessible semantics and keyboard support for external input where applicable.
- Keep painting deterministic and cache static geometry. Repaint only the values/regions that changed.
- Avoid per-frame allocations and expensive blurred layers where a precomputed shadow or layered path gives the same effect.
- Keep all control values in one state source; the displayed state must derive from the controller/project model or engine snapshot.
- Add component screenshot tests/golden tests at representative densities and sizes, but also test actual gestures and state binding.
- Add a visual review checklist with reference captures and approve each component family before applying it throughout the app.

## 10. Visual QA acceptance

A control is accepted only if:

- Geometry is symmetrical/aligned and scale marks are evenly spaced.
- Material layering reads clearly at actual phone size, not only when zoomed in.
- Light, edge highlights and contact shadows are consistent.
- Text and values are readable without pinch zoom.
- ON/OFF/selected/disabled/error states are unambiguous.
- Target size is practical for touch.
- Animation is smooth and synchronized with real state.
- It does not trigger layout overflow or reduce audio stability.
- A control interaction test and a visual regression capture pass.

A workspace is accepted only when it also passes usability review with a real session and real media; a static mock-up is insufficient.
