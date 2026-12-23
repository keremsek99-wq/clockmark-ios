"""Render the App Store frames at 1320 x 2868. Usage: python3 store/render.py <output folder>"""
import sys
from pathlib import Path
from playwright.sync_api import sync_playwright

here, out = Path(__file__).parent, Path(sys.argv[1])
out.mkdir(parents=True, exist_ok=True)
with sync_playwright() as p:
    browser = p.chromium.launch()
    page = browser.new_page(viewport={"width": 6600, "height": 2868})
    page.goto((here / "frames.html").resolve().as_uri())
    page.wait_for_timeout(500)
    for n in range(5):
        page.screenshot(path=out / f"ClockMark-{n + 1}.png", clip={"x": 1320 * n, "y": 0, "width": 1320, "height": 2868})
    browser.close()
