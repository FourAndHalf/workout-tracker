# Milestone Reward Tokens — Research, Concept Selection & Progression Spec

## 1. Research Summary: Gym-Rat Digital Reward Token Concepts

Standard fitness-app gamification (animated confetti, cartoon trophies, rainbow badges, loot-box streaks) clashes with strength-training culture and violates the **Paper & Ink** design philosophy ("a training log you trust, not a game"). To identify a digital reward artifact that dedicated lifters actually want to keep, display, and share, four gym-culture concepts were evaluated against three criteria: **gym-culture resonance**, **unbounded scalability (`1` through `150+` workouts)**, and **Paper & Ink compliance**.

| Concept | Gym Culture Resonance | Scalability (`1` to `150+`) | Paper & Ink Fit | Verdict |
|---|---|---|---|---|
| **1. Calibrated Foundry Plates** *(Precision barbell competition discs)* | **Highest.** Powerlifters, bodybuilders, and strength athletes respect calibrated steel discs—knurled outer rims, recessed inner hubs, bolt circles, and precision weight stamps. It reads as real iron rather than a video-game badge. | **High.** Scales naturally from thin micro-change plates (`1, 5, 10`) to competition discs (`25, 50, 75, 100`) and multi-notch Master Foundry Plates (`150, 200, 250, ...`). | **Excellent.** Concentric hairline geometry, central `50 mm` sleeve bore, and `JetBrains Mono` stamped numeral stay legible from `16–20 px` (Training Crew pills) up to `480 px` (exported PNG cards). | **Selected (Primary Motif)** |
| **2. Foundry Challenge / Sobriety Chips** *(Reeded-edge discipline coins)* | **High.** Mirrors everyday-carry challenge coins and milestone chips celebrating consistency ("one session at a time"). | **High.** Numbered coins scale indefinitely via edge reeding and stamped numerals. | **Strong.** Monochrome charcoal + champagne works well at detail scale, though at `16–24 px` coins can look like generic currency. | **Merged** *(minting ledger & serial metadata on detail sheet and export card)* |
| **3. Embroidered Gym-Bag Patches / Belt Notches** | **Medium.** Nostalgic gym-bag / lifting-belt aesthetic. | **Low–Medium.** Woven thread textures and organic leather cutouts clutter small UI slots. | **Poor.** Decorative textures inside data modules conflict with Paper & Ink's flat-vector discipline. | **Rejected** |
| **4. Brass Locker Key Tags / Dog-Tags** | **Medium.** Minimalist athletic-club heritage. | **Medium.** Rectangular tags lack natural geometric progression past `100`. | **Fair.** Non-square aspect ratio fits poorly inside compact Crew standings rows and circular avatar layouts. | **Rejected** |

---

## 2. Selected Direction: Calibrated Foundry Plates + Challenge-Chip Ledger

The implemented reward system combines **Calibrated Foundry Plates** (visual identity) with **Foundry Challenge Chip** provenance (permanent minting ledger):

1. **Precision Plate Geometry:**
   - Outer calibrated steel rim (`stroke` hairline / weight ring)
   - Perimeter calibration ticks (`tickCount`: `0 → 48`)
   - Recessed inner hub ring (dashed on Veteran `50`/`75` plates)
   - Collar bolt dots (`boltCount`: `0 → 12`)
   - Central `50 mm` barbell sleeve bore
   - Stamped `JetBrains Mono` milestone numeral (`01`, `05`, `10`, `25`, `50`, `75`, `100`, `150`, `200`, …)
   - Double rim (`hasDoubleRim = true`) starting at `100` (`Centurion Plate`) and rank notches (`masterRank = (N - 100) ~/ 50`) for `150+` Master Plates.

2. **Permanent Minting Ledger:**
   - Every unlocked milestone persists permanently in SQLite (`milestone_tokens` table) with `milestoneCount`, `tokenCode`, `title`, `unlockedAt`, `workoutCountAtUnlock`, and optional `triggerSessionId`.
   - Partial data clears (`clearUserDataSince`) never revoke already-minted tokens; only a full data wipe (`clearUserData`) clears the vault.
   - Users upgrading with existing completed sessions are automatically and idempotently backfilled for all milestones already reached.

---

## 3. Paper & Ink Visual Rules

- **Typography:** `Geist` (`AppText.family`) for all token titles, subtitles, and metadata labels; `JetBrains Mono` (`AppText.mono` / `AppText.metric*`) exclusively for stamped plate numerals, workout counts, and unlock dates.
- **Color Discipline:**
  - Unlocked tokens use neutral ink & surface tokens (`colors.primary`, `colors.surface`, `colors.border`).
  - **Champagne (`colors.tertiary` / `colors.tertiaryContainer`)** is strictly budgeted to **at most one element per screen** (the featured next-milestone / highest-plate highlight on Home, Vault hero, standalone PNG export card, or at most the first unlock pill in Training Crew), and **never touches coral**.
  - **Coral (`colors.accent*`)** is reserved for at most one primary `AccentButton` per screen (e.g., `'Share latest token'` in the Milestone Vault; `0` coral actions in active Training Crew).
  - Locked future milestones render as quiet dashed `colors.track` silhouettes with muted labels.
  - **No** rainbow IPF plate colors, gradients, confetti, drop shadows, or emoji in data fields.

---

## 4. Complete Milestone Progression Table

Progression mirrors `nextWorkoutMilestone(int totalWorkouts)` in `lib/features/home/home_providers.dart`:
fixed steps `[1, 5, 10, 25, 50, 75, 100]`, followed by `150 + 50k` (`150, 200, 250, 300, ...`) indefinitely.

| Workouts (`N`) | Token Code | Stamp | Token Title | Subtitle | Tier (`MilestoneTier`) | Bolts | Ticks | Rim & Rank |
|---|---|---|---|---|---|---|---|---|
| `1` | `plate_1` | `01` | `Collar Pin` | `First session on the bar` | `entry` | `0` | `0` | Single rim (`masterRank: 0`) |
| `5` | `plate_5` | `05` | `Change Plate` | `Five sessions logged` | `entry` | `2` | `0` | Single rim (`masterRank: 0`) |
| `10` | `plate_10` | `10` | `Ten Plate` | `Double digits under load` | `foundation` | `3` | `12` | Single rim (`masterRank: 0`) |
| `25` | `plate_25` | `25` | `Quarter-Century` | `25 sessions of showing up` | `foundation` | `4` | `16` | Single rim (`masterRank: 0`) |
| `50` | `plate_50` | `50` | `Fifty Iron` | `Half-century in the log` | `veteran` | `6` | `24` | Single rim + dashed hub (`masterRank: 0`) |
| `75` | `plate_75` | `75` | `Heavy Iron` | `75 workouts completed` | `veteran` | `8` | `32` | Single rim + dashed hub (`masterRank: 0`) |
| `100` | `plate_100` | `100` | `Centurion Plate` | `Triple-digit consistency` | `centurion` | `10` | `40` | **Double rim** (`masterRank: 0`) |
| `150` | `plate_150` | `150` | `Master Plate · 150` | `150 workouts in the foundry` | `master` | `12` | `48` | **Double rim** + `masterRank: 1` |
| `200` | `plate_200` | `200` | `Master Plate · 200` | `200 workouts in the foundry` | `master` | `12` | `48` | **Double rim** + `masterRank: 2` |
| `250` | `plate_250` | `250` | `Master Plate · 250` | `250 workouts in the foundry` | `master` | `12` | `48` | **Double rim** + `masterRank: 3` |
| `150 + 50k` (`k >= 0`) | `plate_<N>` | `<N>` | `Master Plate · <N>` | `<N> workouts in the foundry` | `master` | `12` | `48` | **Double rim** + `masterRank = (N - 100) ~/ 50` |
