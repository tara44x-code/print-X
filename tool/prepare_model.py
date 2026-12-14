"""ينزّل نموذج حذف الخلفية (silueta من rembg) ويصغّره (int8) ويحطه بـ assets/models/bg.onnx.
مع --compare يطلع صورة مقارنة على صور أمثلة rembg حتى نتأكد من الجودة."""
import os
import subprocess
import sys
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
URL = "https://github.com/danielgatis/rembg/releases/download/v0.0.0/silueta.onnx"
RAW = os.path.join(ROOT, "build", "silueta.onnx")
OUT = os.path.join(ROOT, "assets", "models", "bg.onnx")


def main():
    os.makedirs(os.path.dirname(RAW), exist_ok=True)
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    if not os.path.exists(OUT):
        if not os.path.exists(RAW):
            print("downloading model...")
            urllib.request.urlretrieve(URL, RAW)
        import onnx
        from onnx import numpy_helper
        from onnxruntime.quantization import QuantType, quantize_dynamic

        # الأوزان بهذا النموذج مخزونة كـ Constant: نحولها initializers حتى تتصغر.
        m = onnx.load(RAW)
        keep = []
        n_const = 0
        for node in m.graph.node:
            if node.op_type == "Constant" and len(node.output) == 1:
                t = next((a.t for a in node.attribute if a.name == "value"), None)
                if t is not None and t.ByteSize() > 0:
                    arr = numpy_helper.to_array(t)
                    m.graph.initializer.append(numpy_helper.from_array(arr, node.output[0]))
                    n_const += 1
                    continue
            keep.append(node)
        del m.graph.node[:]
        m.graph.node.extend(keep)
        print("constants moved:", n_const, "initializers:", len(m.graph.initializer))
        prep = RAW.replace(".onnx", "_init.onnx")
        onnx.save(m, prep)
        quantize_dynamic(prep, OUT, weight_type=QuantType.QUInt8,
                         op_types_to_quantize=["Conv", "MatMul"])
        if os.path.getsize(OUT) > 0.7 * os.path.getsize(RAW):
            print("quantization did not shrink the model")
    print("model:", round(os.path.getsize(OUT) / 1e6, 1), "MB")
    if "--compare" in sys.argv or "--check" in sys.argv:
        import onnxruntime as ort
        ort.InferenceSession(OUT)  # يتأكد إن النموذج ينفتح
    if "--compare" in sys.argv:
        compare()


def compare():
    import numpy as np
    import onnxruntime as ort
    from PIL import Image

    ex = os.path.join(ROOT, "build", "rembg")
    if not os.path.exists(ex):
        subprocess.run(["git", "clone", "-q", "--depth", "1",
                        "https://github.com/danielgatis/rembg", ex], check=True)
    s = ort.InferenceSession(OUT)
    tiles = []
    for name in ["girl-1", "girl-2", "girl-3"]:
        im = Image.open(os.path.join(ex, "examples", name + ".jpg")).convert("RGB")
        im.thumbnail((600, 600))
        x = np.asarray(im.resize((320, 320), Image.BILINEAR)).astype(np.float32)
        x /= max(x.max(), 1e-6)
        x = ((x - [0.485, 0.456, 0.406]) / [0.229, 0.224, 0.225]).transpose(2, 0, 1)[None]
        o = s.run(None, {s.get_inputs()[0].name: x.astype(np.float32)})[0][0, 0]
        o = (o - o.min()) / (o.max() - o.min() + 1e-6)
        a = Image.fromarray((o * 255).astype(np.uint8)).resize(im.size, Image.BILINEAR)
        bg = Image.new("RGB", im.size, (43, 108, 176))
        bg.paste(im, (0, 0), a)
        tiles.append(im.resize((240, 300)))
        tiles.append(bg.resize((240, 300)))
    sheet = Image.new("RGB", (480, 900))
    for i, t in enumerate(tiles):
        sheet.paste(t, ((i % 2) * 240, (i // 2) * 300))
    os.makedirs(os.path.join(ROOT, "test", "goldens"), exist_ok=True)
    sheet.save(os.path.join(ROOT, "test", "goldens", "bg_model_check.png"))
    print("comparison saved")


if __name__ == "__main__":
    main()
