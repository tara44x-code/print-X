"""يفتح نسخة الويب بمتصفح Chromium (مقاس آيباد وموبايل) ويصورها ويسجل أخطاء الكونسول."""
import os
import sys

from playwright.sync_api import sync_playwright

URL = "http://localhost:8765/print-X/"
OUT = "/tmp/webshots"
os.makedirs(OUT, exist_ok=True)
errors = []
with sync_playwright() as p:
    b = p.chromium.launch()
    for name, w, h in [("ipad", 820, 1180), ("phone", 390, 844)]:
        pg = b.new_page(viewport={"width": w, "height": h}, device_scale_factor=1)
        pg.on("console", lambda m: m.type == "error" and errors.append(m.text))
        pg.on("pageerror", lambda e: errors.append(str(e)))
        pg.goto(URL)
        pg.wait_for_timeout(9000)
        pg.screenshot(path=f"{OUT}/{name}_home.png")
        pg.close()
    b.close()
with open(f"{OUT}/console.txt", "w") as f:
    f.write("\n".join(errors) or "no errors")
print("console errors:", len(errors))
for e in errors[:20]:
    print(" -", e[:300])
