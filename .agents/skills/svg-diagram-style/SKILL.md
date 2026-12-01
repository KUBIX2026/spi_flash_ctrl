---
name: svg-diagram-style
description: >-
  [Tooling] Defines and enforces the repository's native SVG visual design system
  (soft dark-mode-safe figure card canvas, canonical draw.io pastel palette, Arial
  typography, title/footer framing, uniform #333 arrows, anti-clutter rules, and visual
  verification) for all diagrams under diagrams/.
---

# SVG Diagram Visual Design System (`svg-diagram-style`)

## Purpose & Scope

Capability family: **Tooling** (applies across **G1–G7** whenever creating, updating, or reviewing engineering diagrams in `diagrams/architecture/`, `diagrams/design/`, `diagrams/protocol/`, and `diagrams/integration/`). Ensures every SVG matches the repository's native draw.io-inspired visual language so all chapters read as one cohesive engineering document.

## Reference Diagrams (Source of Truth)

All new or redesigned SVGs must visually match these original project diagrams:
- Architecture & Context: `diagrams/architecture/system_overview.svg`, `diagrams/architecture/system_context.svg`, `diagrams/architecture/methodology.svg`
- Physical & Protocol: `diagrams/protocol/connection_fpga_flash.svg`, `diagrams/protocol/memory_hierarchy.svg`, `diagrams/protocol/address_decomposition.svg`
- Timing & Waveforms: `diagrams/protocol/spi_mode0_timing.svg`, `diagrams/protocol/waveform_wren.svg`, `diagrams/protocol/waveform_read.svg`, `diagrams/protocol/waveform_fast_read.svg`

## Canonical Design System

### 1. Canvas & Sizing
- **Soft figure card canvas (light & dark mode legible):** Place a subtle off-white rounded card `<rect data-canvas="bg" x="0.5" y="0.5" width="W-1" height="H-1" rx="10" fill="#f8f9fb" stroke="#d0d7de" stroke-width="1"/>` right after `</defs>` so dark text (`#333`) and charcoal wires remain crisp in both GitHub/VS Code dark mode and light mode.
- **Root element:** `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 W H" width="100%" height="100%">`.
- **Width budget:** Keep `viewBox` width between **`640` and `900`** for block, architecture, protocol, and flowchart diagrams so they render cleanly at 1:1 legibility inside Markdown pages. Wider canvases (`980–1150`) are reserved only for long linear chains (`methodology.svg`) or multi-byte SPI waveforms (`waveform_read.svg`).

### 2. Framing (Title & Takeaway Footer)
- **Top title:** Centered 1-line title (`x = W/2`, `y = 24–26`), `font-size: 14px`, `font-weight: bold`, `fill: #333`.
- **Bottom takeaway:** Centered 1-line italic caption/note (`x = W/2`, `y = H - 14..24`), `font-size: 10px`, `font-style: italic`, `fill: #666`.

### 3. Semantic Pastel Palette (draw.io Standard)

| Semantic Role | Fill | Stroke | Typical Use |
|---|---|---|---|
| **Blue** | `#dae8fc` | `#6c8ebf` | CPU / FemtoRV32 SoC, Software / Firmware, Opcode / `MOSI` |
| **Green** | `#d5e8d4` | `#82b366` | SPI-Flash Controller / RTL Module, `MISO` / RX Data |
| **Orange** | `#ffe6cc` | `#d79b00` | Address Decoder, Address bytes (`A[23:0]`), Staging / Sector |
| **Yellow** | `#fff2cc` | `#d6b656` | SoC Read MUX, Decision diamonds, Page / Control |
| **Red** | `#f8cecc` | `#b85450` | External SPI NOR Flash (`W25Q128JV`), Status Flags, Dummy / Error |
| **Purple** | `#e1d5e7` | `#9673a6` | Terminal Start/End nodes (`rx="18"`) |
| **Gray / Neutral** | `#e8e8e8` | `#999999` | High-Z (`MISO`), Don't care (`MOSI`), idle/reserved |
| **Timing Accents** *(waveforms only)* | — | `#e74c3c` (dashed), `#27ae60` (solid) | Sample edge markers (`leading`) and change edge markers (`trailing`) |

### 4. Typography (`'Arial', sans-serif`)
Define reusable classes cleanly inside `<defs><style>`:
- **Primary block title:** `13.5–14px`, `font-weight: bold`, `fill: #333`
- **Block subtitle:** `11px`, `fill: #555` or `#666`
- **Compact block detail lines:** `10–10.5px`, `fill: #666` (or `#888` / `#999` for secondary hints)
- **Bus / wire primary label:** `11px`, `font-weight: bold`, `fill: #333` (placed cleanly above the wire)
- **Bus / wire detail label:** `9.5–10px`, `fill: #555` or `#666` (placed cleanly below the wire)

### 5. Geometry & Arrows
- **Major architecture / system blocks:** `rx="8"`, `stroke-width="2"`.
- **Secondary / flowchart step blocks:** `rx="6"`, `stroke-width="1.5"`.
- **Uniform wires & arrows:** Dark charcoal `stroke="#333"`, `stroke-width="1.8"` to `"2"`, with sharp `#333` triangular arrowhead markers (`<polygon points="0 0, 10 3.5, 0 7" fill="#333"/>` or `<path d="M0,0 L10,5 L0,10 Z" fill="#333"/>`).
- **Channel / group headers (when needed):** Subtle `11px bold #666` text over thin `#bbb` horizontal bracket lines — never loud colored banner rectangles.

### 6. Nomenclature in Diagrams
- Technical **English** throughout.
- Hexadecimal values in `0xNN` notation (never `NNh`).
- Active-low signals written with trailing `#` (`CS#`, `WP#`, `HOLD#`).
- SoC peripheral chip select written `CSC` / `cs3`.

### 7. Camargo Geometric Conventions & Modularity Rules
- **Max ~8–10 functional blocks per SVG:** Split peripheral architecture (`diagrams/architecture/controller_architecture.svg`), shared physical datapath (`datapath_spi_master.svg`), and command controller sub-datapath (`datapath_*_ctrl.svg`).
- **Flowcharts (`flow_*.svg`):** Rounded start/end terminals, decision diamonds (`◇`), operation rectangles (`□`), and optional dotted callout arrows (`···>`) pointing to the implied hardware component.
- **Edge-Pin Datapaths (`datapath_*.svg`):** Crisp rectangles (`rx="2"`) with the bold module/register name on one side, **pin labels along the inner edges** (`LD`, `SH`, `CLR`, `INC`, `EN`, `SEL`, `D`), thicker primary data arrows (`stroke-width="2.0"`), and thin grouped control/status wires (`stroke-width="1.2"`).
- **Circular FSM Diagrams (`asm_*.svg`):** **Circles (`<circle>`)** for states (state name + binary code + active Moore outputs inside; footer states unlisted outputs = `0`) connected by directed arrows labeled `condition / MEALY_ACTION`.
- **No signal dumps inside boxes:** Keep blocks compact; never embed prose or multi-line signal inventories inside `Control` or `MUX` boxes.

## Step-by-Step Authoring & Verification Workflow

1. **Plan layout within `640–900` px width:** Keep boxes uncluttered with short labels (`2–4` lines per block). Move lengthy prose, full register tables, and design rules into the companion Markdown document.
2. **Author flat semantic SVG:** Use `<defs><style>` + uniform `#333` markers, `<rect data-canvas="bg" ...>` soft figure card, top title, and bottom italic footer.
3. **Validate XML & render PNG preview:**
   ```bash
   python3 -c "import xml.etree.ElementTree as ET; ET.parse('<diagram>.svg')"
   rsvg-convert -w <viewBox_width> -b '#0d1117' <diagram>.svg -o <scratch_preview.png>
   ```
   *(Rendering against `-b '#0d1117'` previews GitHub Dark Mode legibility directly.)*
4. **Visually inspect the PNG** via `read_file`: verify zero clipped text, zero overlapping labels/arrows, balanced padding inside every box, and clear visual harmony with `system_overview.svg` and `connection_fpga_flash.svg`.

## Quality & Validation Criteria

- Valid SVG XML with the soft `<rect data-canvas="bg" ... fill="#f8f9fb" stroke="#d0d7de" rx="10"/>` card so dark-mode contrast is clean.
- `viewBox` width `<= 900` (unless an explicit waveform/timeline exception applies).
- All block fills/strokes belong to the canonical draw.io pastel palette and all arrows use `#333`.
- Centered `14px bold #333` title at top and centered `10px italic #666` takeaway footer at bottom.
- Rendered PNG passes visual inspection with zero text overlap or clipping.

## Constraints & Anti-Patterns

- **Forbidden:** Dark-theme or transparent-only canvases that make `#333` labels invisible on `#0d1117` / `#1e1e1e` backgrounds, or harsh `#ffffff` full-bleed rectangles without rounded framing.
- **Forbidden:** Rainbow-colored wires/arrows or loud filled channel banner boxes.
- **Forbidden:** Nested white sub-cards inside pastel blocks or outer gray container panels on architecture diagrams.
- **Forbidden:** Long prose paragraphs or full MMIO register tables embedded inside an SVG — document those in Markdown alongside the figure.
