# convert.py <onnx> <out.mlpackage>: the open-source plate reader as a Core ML model, by way of PyTorch.
# The Core ML model takes a 128 by 64 RGB picture and gives "plate" (10 character slots by 37 characters) and "region".
import sys, numpy as np, onnx, torch, coremltools as ct, onnxruntime as ort
from onnx2torch import convert
src, dst = sys.argv[1], sys.argv[2]
m = onnx.load(src)
# Fix the batch to one picture so shapes are static.
for t in list(m.graph.input) + list(m.graph.output):
    t.type.tensor_type.shape.dim[0].dim_value = 1
net = convert(m).eval()
class Wrap(torch.nn.Module):
    def __init__(self, net): super().__init__(); self.net = net
    def forward(self, image):            # image: 1 x 3 x 64 x 128, 0...255, as Core ML hands a picture over
        x = image.permute(0, 2, 3, 1)    # the model wants 1 x 64 x 128 x 3
        plate, region = self.net(x)
        return plate, region
w = Wrap(net).eval()
x = torch.randint(0, 256, (1, 3, 64, 128)).float()
ref = ort.InferenceSession(src, providers=['CPUExecutionProvider']).run(None, {'input': x.permute(0, 2, 3, 1).numpy().astype(np.uint8)})
with torch.no_grad(): out = w(x)
print('torch vs onnx, largest difference:', float(np.abs(out[0].numpy() - ref[0]).max()), float(np.abs(out[1].numpy() - ref[1]).max()))
traced = torch.jit.trace(w, x, strict=False)
ml = ct.convert(traced, inputs=[ct.ImageType(name='image', shape=(1, 3, 64, 128), color_layout=ct.colorlayout.RGB)],
                outputs=[ct.TensorType(name='plate'), ct.TensorType(name='region')], **(dict(convert_to='neuralnetwork') if dst.endswith('.mlmodel') else dict(minimum_deployment_target=ct.target.iOS17, convert_to='mlprogram')))
ml.author = 'ankandrew (fast-plate-ocr), converted for PlateTrail'
ml.license = 'MIT'
ml.short_description = 'Reads a licence plate from a tight crop: ten character slots, 37 characters each. cct-s-v2-global from fast-plate-ocr.'
ml.save(dst)
from PIL import Image
img = Image.fromarray(x[0].permute(1, 2, 0).numpy().astype(np.uint8), 'RGB')
got = ml.predict({'image': img})
print('core ml vs onnx, largest difference:', float(np.abs(got['plate'] - ref[0]).max()), float(np.abs(got['region'] - ref[1]).max()))
