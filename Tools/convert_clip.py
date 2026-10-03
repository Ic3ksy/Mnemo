"""Converts the multilingual CLIP text and image encoders to Core ML.

Text:  sentence-transformers/clip-ViT-B-32-multilingual-v1 (Apache 2.0)
Image: openai/clip-vit-base-patch32 (MIT) -- the image tower the text model was aligned to.

Usage (Python 3.11):
    pip install "coremltools>=8.3" torch==2.5.1 "transformers<4.50" sentence-transformers pillow
    python Tools/convert_clip.py Mnemo/AI/Models
"""
import shutil
import sys
from pathlib import Path

import coremltools as ct
import coremltools.optimize.coreml as cto
import numpy as np
import torch
from sentence_transformers import SentenceTransformer
from transformers import CLIPModel

SEQUENCE_LENGTH = 128  # must match CLIPEncoder.sequenceLength
OUT = Path(sys.argv[1] if len(sys.argv) > 1 else "Mnemo/AI/Models")
OUT.mkdir(parents=True, exist_ok=True)


class TextEncoder(torch.nn.Module):
    def __init__(self, st):
        super().__init__()
        self.bert = st[0].auto_model
        self.dense = st[2].linear

    def forward(self, input_ids, attention_mask):
        hidden = self.bert(input_ids=input_ids, attention_mask=attention_mask).last_hidden_state
        mask = attention_mask.unsqueeze(-1).to(hidden.dtype)
        pooled = (hidden * mask).sum(1) / mask.sum(1).clamp(min=1e-9)
        embedding = self.dense(pooled)
        return embedding / embedding.norm(dim=-1, keepdim=True)


class ImageEncoder(torch.nn.Module):
    def __init__(self, clip):
        super().__init__()
        self.vision = clip.vision_model
        self.projection = clip.visual_projection
        self.register_buffer("mean", torch.tensor([0.48145466, 0.4578275, 0.40821073]).view(1, 3, 1, 1))
        self.register_buffer("std", torch.tensor([0.26862954, 0.26130258, 0.27577711]).view(1, 3, 1, 1))

    def forward(self, image):  # RGB in 0...1
        pooled = self.vision(pixel_values=(image - self.mean) / self.std).pooler_output
        embedding = self.projection(pooled)
        return embedding / embedding.norm(dim=-1, keepdim=True)


def quantize(model):
    config = cto.OptimizationConfig(global_config=cto.OpLinearQuantizerConfig(mode="linear_symmetric"))
    return cto.linear_quantize_weights(model, config=config)


def save(model, name):
    path = OUT / f"{name}.mlpackage"
    shutil.rmtree(path, ignore_errors=True)
    model.save(str(path))
    print("saved", path)


st = SentenceTransformer("sentence-transformers/clip-ViT-B-32-multilingual-v1", device="cpu")
text = TextEncoder(st).eval()
ids = torch.zeros(1, SEQUENCE_LENGTH, dtype=torch.int32)
mask = torch.ones(1, SEQUENCE_LENGTH, dtype=torch.int32)
text_model = ct.convert(
    torch.jit.trace(text, (ids, mask), strict=False),
    inputs=[ct.TensorType("input_ids", shape=ids.shape, dtype=np.int32),
            ct.TensorType("attention_mask", shape=mask.shape, dtype=np.int32)],
    outputs=[ct.TensorType("embedding")],
    minimum_deployment_target=ct.target.macOS14,
)
save(quantize(text_model), "MnemoTextEncoder")
vocab = Path(st[0].tokenizer.save_vocabulary(str(OUT))[0])
vocab.rename(OUT / "clip-vocab.txt")

clip = CLIPModel.from_pretrained("openai/clip-vit-base-patch32")
image = ImageEncoder(clip).eval()
pixels = torch.rand(1, 3, 224, 224)
image_model = ct.convert(
    torch.jit.trace(image, pixels, strict=False),
    inputs=[ct.ImageType("image", shape=pixels.shape, scale=1 / 255.0, color_layout=ct.colorlayout.RGB)],
    outputs=[ct.TensorType("embedding")],
    minimum_deployment_target=ct.target.macOS14,
)
save(quantize(image_model), "MnemoImageEncoder")
