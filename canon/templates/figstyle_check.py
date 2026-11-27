"""figstyle_check.py -- draw figures at their PRINTED size and refuse to save unreadable ones (LLM-LAMMPS canon template).

Why (the user 2026-11-26: "noone can read the figures, they are way too small! please always make sure the figures and labels
can be read"): a figure drawn 16 in wide with 11 pt labels and scaled to the 7.0 in text width of an A4 report prints at
4.8 pt. Rule (canon/preferences.md "Plot defaults"): draw every figure at the width it is printed, and save it with
save_checked(), which refuses to write a figure whose smallest text would print below the target's minimum size.

Promoted 2026-11-27 (designer 2026-11-27-1600-designer-inbox-and-tool-cards) from
<SIM_ROOT>/CONVEX-HULL-0K-Ni-Cu/report_figstyle.py (<AUTHOR>, created with LLM-LAMMPS, 2026-11-26); targets added.

Usage (copy this file next to the project's plotting scripts, or put canon/templates on sys.path):
    from figstyle_check import TARGETS, apply_style, save_checked
    apply_style('report')
    fig, ax = plt.subplots(figsize=(TARGETS['report']['width_in'], 3.2))
    ...
    save_checked(fig, 'fig_hull_EAM-vs-ACE.png', target='report')

Targets (printed width in inches, smallest allowed printed text in pt):
    report  7.0 in (A4 text width, 178 mm)      >= 7 pt
    paper1  3.35 in (journal single column)      >= 7 pt
    paper2  6.89 in (journal double column)      >= 7 pt
    slide   10.8 in (slide-template content area 27.5 cm) >= 14 pt
Renders and image composites (OVITO/ovzm, PIL) are NOT checked here: for PIL set font pixels from printed points,
px = pt x W_px / (W_in x 72), and look at the page / the deck PDF at 100 dpi.
Author: <AUTHOR> (created with LLM-LAMMPS) 2026-11-26/27
"""
import matplotlib.pyplot as plt
from matplotlib.text import Text

TARGETS = {
    'report': {'width_in': 7.0, 'min_pt': 7.0, 'base_pt': 9.0},
    'paper1': {'width_in': 3.35, 'min_pt': 7.0, 'base_pt': 8.0},
    'paper2': {'width_in': 6.89, 'min_pt': 7.0, 'base_pt': 8.5},
    'slide': {'width_in': 10.8, 'min_pt': 14.0, 'base_pt': 16.0},
}


def apply_style(target='report'):
    """rcParams for a figure drawn at the target's printed width (no later scaling)."""
    b = TARGETS[target]['base_pt']
    plt.rcParams.update({'font.size': b, 'axes.titlesize': b + 0.5, 'axes.labelsize': b, 'xtick.labelsize': b - 0.5,
                         'ytick.labelsize': b - 0.5, 'legend.fontsize': b - 0.5, 'figure.titlesize': b + 1,
                         'savefig.dpi': 300, 'font.family': 'DejaVu Sans', 'axes.linewidth': 0.8,
                         'lines.linewidth': 1.4, 'lines.markersize': 4.5})


def save_checked(fig, path, target='report', min_pt=None, dpi=300, tight=True, extra_ext=()):
    """Save, then verify the printed size of the smallest text: fontsize x (printed width / saved width in inches).

    Raises SystemExit if any visible text prints below min_pt (default: the target's) or, with tight=False, is clipped.
    Returns the smallest printed text size in pt.
    """
    t = TARGETS[target]
    width_in = t['width_in']
    min_pt = t['min_pt'] if min_pt is None else min_pt
    kw = dict(dpi=dpi)
    if tight:
        kw.update(bbox_inches='tight', pad_inches=0.03)
    fig.savefig(path, **kw)
    for e in extra_ext:
        fig.savefig(path.rsplit('.', 1)[0] + '.' + e, **kw)
    from PIL import Image
    w_in = Image.open(path).size[0] / dpi
    scale = min(1.0, width_in / w_in) if w_in > 0 else 1.0
    fig.canvas.draw()
    skip = set()   # tick labels of ticks outside the view limits are kept by matplotlib but never drawn
    for ax in fig.axes:
        for axis, lim in ((ax.xaxis, ax.get_xlim()), (ax.yaxis, ax.get_ylim())):
            lo, hi = min(lim), max(lim)
            for tk in axis.get_major_ticks() + axis.get_minor_ticks():
                if not (lo - 1e-9 * (hi - lo) <= tk.get_loc() <= hi + 1e-9 * (hi - lo)):
                    skip.update({id(tk.label1), id(tk.label2)})
    texts = [x for x in fig.findobj(Text) if x.get_visible() and x.get_text().strip() and id(x) not in skip]
    bad = sorted({(round(x.get_fontsize() * scale, 2), x.get_text()[:40].replace('\n', ' ')) for x in texts
                  if x.get_fontsize() * scale < min_pt - 1e-6})
    smallest = min((x.get_fontsize() for x in texts), default=0) * scale
    print(f'save_checked[{target}]: {path}: saved width {w_in:.2f} in -> printed scale {scale:.2f}; '
          f'smallest printed text {smallest:.1f} pt (minimum {min_pt} pt)')
    if not tight:   # without a tight box, text outside the canvas is cut off
        r = fig.canvas.get_renderer()
        fb = fig.bbox
        cut = [x.get_text()[:30].replace('\n', ' ') for x in texts
               if (lambda b: b.x0 < fb.x0 - 1 or b.x1 > fb.x1 + 1 or b.y0 < fb.y0 - 1 or b.y1 > fb.y1 + 1)(
                   x.get_window_extent(r))]
        if cut:
            raise SystemExit(f'CLIPPED text in {path}: {cut[:4]}')
    if bad:
        raise SystemExit(f'UNREADABLE figure {path}: {len(bad)} text(s) print below {min_pt} pt, e.g. {bad[:4]}')
    return smallest
