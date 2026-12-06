"""Impostors of the trees (R331, ADR 0047): each tree's fourth form, three cards (two upright,
crossed, and one flat for cameras above) carrying the tree as the full model renders from the
side and from above, so a forest a kilometre off costs a few triangles a tree instead of a
hundred cards. Run with
scripts/art.sh blender --background --factory-startup --python art/vegetation/impostors.py
(optionally `-- conifer_tall broadleaf_round` for some). These are rendering assets, not
world-placement models: keep them out of models.json.

Writes app/assets/models/vegetation/impostors/<name>.webp, an atlas of the three views (front,
side, top, each SIZE × SIZE, left to right), its colours the textures' own, unlit and untinted:
the app tints the leaves per tree as it does the full model, by <name>_mask.webp, white where
leaves, needles or fronds are and black on bark; and impostors.json, the views' extents in
metres, from which the app builds the cards.
"""
import json
import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build as trees  # noqa: E402

SIZE = 512
OUT = os.path.join(trees.OUT, "impostors")
TEXTURES = os.path.normpath(os.path.join(trees.HERE, "..", "..", "app", "assets", "textures"))
# As vegetation_models.gd gives the materials their textures: the bark's tile in metres.
BARK_TILE = 1.2
# Views: the direction the camera looks along, and which way is up in the picture.
VIEWS = (("front", (0.0, 1.0, 0.0), (0.0, 0.0, 1.0)),
         ("side", (-1.0, 0.0, 0.0), (0.0, 0.0, 1.0)),
         ("top", (0.0, 0.0, -1.0), (0.0, 1.0, 0.0)))
KINDS = ("conifer", "broadleaf", "palm", "banana")


def _image(name):
    path = os.path.join(TEXTURES, name)
    image = bpy.data.images.get(os.path.basename(path))
    return image or bpy.data.images.load(path)


def _emission(material, colour=None, image=None, alpha_from_image=False, scale=None):
    """`material` drawn as an unlit colour or image: what the texture holds, no light, no
    shade, as the full model's textures are read."""
    material.use_nodes = True
    nodes = material.node_tree.nodes
    links = material.node_tree.links
    nodes.clear()
    output = nodes.new("ShaderNodeOutputMaterial")
    emission = nodes.new("ShaderNodeEmission")
    links.new(emission.outputs["Emission"], output.inputs["Surface"])
    if image is None:
        emission.inputs["Color"].default_value = (*colour, 1.0)
        return
    texture = nodes.new("ShaderNodeTexImage")
    texture.image = image
    texture.interpolation = "Linear"
    if scale is not None:
        mapping = nodes.new("ShaderNodeMapping")
        mapping.inputs["Scale"].default_value = (scale, scale, 1.0)
        coordinates = nodes.new("ShaderNodeTexCoord")
        links.new(coordinates.outputs["UV"], mapping.inputs["Vector"])
        links.new(mapping.outputs["Vector"], texture.inputs["Vector"])
    if colour is None:
        links.new(texture.outputs["Color"], emission.inputs["Color"])
    else:
        emission.inputs["Color"].default_value = (*colour, 1.0)
    if alpha_from_image:
        # Cut out as the app cuts the cards out (ALPHA_SCISSOR at 0.5).
        mix = nodes.new("ShaderNodeMixShader")
        transparent = nodes.new("ShaderNodeBsdfTransparent")
        clip = nodes.new("ShaderNodeMath")
        clip.operation = "GREATER_THAN"
        clip.inputs[1].default_value = 0.5
        links.new(texture.outputs["Alpha"], clip.inputs[0])
        links.new(clip.outputs["Value"], mix.inputs["Fac"])
        links.new(transparent.outputs["BSDF"], mix.inputs[1])
        links.new(emission.outputs["Emission"], mix.inputs[2])
        links.new(mix.outputs["Shader"], output.inputs["Surface"])
        material.blend_method = "CLIP"


def _materials(obj, mask):
    """The object's materials as the pass needs them: the textures' colours, or the leaf mask."""
    for material in obj.data.materials:
        name = material.name
        if name in ("leaves", "needles"):
            image = _image(name + "_albedo.webp")
            _emission(material, colour=(1.0, 1.0, 1.0) if mask else None, image=image,
                      alpha_from_image=True)
        elif name == "frond":
            # Solid fronds take their whole colour from the tree's tint in the app.
            _emission(material, colour=(1.0, 1.0, 1.0))
        elif name == "trunk":
            if mask:
                _emission(material, colour=(0.0, 0.0, 0.0))
            else:
                _emission(material, image=_image("bark_albedo.webp"), scale=1.0 / BARK_TILE)
        else:
            _emission(material, colour=(0.0, 0.0, 0.0) if mask else (0.5, 0.5, 0.5))


def _scene():
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x = SIZE
    scene.render.resolution_y = SIZE
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    # The textures' own values: no view transform, no exposure.
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.look = "None"
    scene.display_settings.display_device = "sRGB"
    camera = bpy.data.objects.new("impostor_camera", bpy.data.cameras.new("impostor_camera"))
    camera.data.type = "ORTHO"
    camera.data.clip_start = 0.01
    camera.data.clip_end = 1000.0
    scene.collection.objects.link(camera)
    scene.camera = camera
    return scene, camera


def _bounds(obj):
    corners = [obj.matrix_world @ Vector(corner) for corner in obj.bound_box]
    low = Vector([min(c[i] for c in corners) for i in range(3)])
    high = Vector([max(c[i] for c in corners) for i in range(3)])
    return low, high


def _render_view(scene, camera, low, high, look, up, path):
    """Renders the model seen along `look` into `path`, the picture's square covering the
    model's extent across the view, centred on the model; returns the extent (metres across
    the picture, and up it) and where the picture's centre lies in the model's frame."""
    look = Vector(look).normalized()
    up = Vector(up).normalized()
    right = look.cross(up).normalized()
    centre = (low + high) / 2
    corners = [Vector((x, y, z)) for x in (low.x, high.x) for y in (low.y, high.y)
               for z in (low.z, high.z)]
    across = max(abs((c - centre).dot(right)) for c in corners) * 2
    tall = max(abs((c - centre).dot(up)) for c in corners) * 2
    extent = max(across, tall) * 1.02
    depth = max(abs((c - centre).dot(look)) for c in corners) * 2
    camera.data.ortho_scale = extent
    # A camera looks along its -Z, with X to the picture's right and Y up it.
    rotation = Matrix((right, up, -look)).transposed().to_4x4()
    camera.matrix_world = Matrix.Translation(centre - look * (depth + 1.0)) @ rotation
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    return extent, [centre.x, centre.y, centre.z]


def _atlas(paths, out):
    """The three views side by side in one image, written as WebP."""
    atlas = bpy.data.images.new("atlas", SIZE * len(paths), SIZE, alpha=True)
    pixels = [0.0] * (SIZE * len(paths) * SIZE * 4)
    for index, path in enumerate(paths):
        view = bpy.data.images.load(path)
        view_pixels = list(view.pixels)
        for row in range(SIZE):
            start = (row * SIZE * len(paths) + index * SIZE) * 4
            source = row * SIZE * 4
            pixels[start:start + SIZE * 4] = view_pixels[source:source + SIZE * 4]
        bpy.data.images.remove(view)
    atlas.pixels = pixels
    atlas.filepath_raw = out
    atlas.file_format = "WEBP"
    atlas.save()
    bpy.data.images.remove(atlas)


def main():
    os.makedirs(OUT, exist_ok=True)
    wanted = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    manifest_path = os.path.join(OUT, "impostors.json")
    manifest = {}
    if os.path.exists(manifest_path):
        with open(manifest_path, encoding="utf-8") as file:
            manifest = json.load(file)
    for spec in trees.CATALOGUE:
        if spec["kind"] not in KINDS or (wanted and spec["name"] not in wanted):
            continue
        name = spec["name"]
        entry = {"views": {}}
        for mask in (False, True):
            bpy.ops.wm.read_factory_settings(use_empty=True)
            scene, camera = _scene()
            mesh, _height = trees.KINDS[spec["kind"]](spec)
            obj = trees.to_object(mesh, name)
            _materials(obj, mask)
            bpy.context.view_layer.update()
            low, high = _bounds(obj)
            entry["height"] = round(high.z, 3)
            entry["radius"] = round(max(high.x, -low.x, high.y, -low.y), 3)
            paths = []
            for view, look, up in VIEWS:
                path = os.path.join(OUT, f"_{name}_{view}{'_mask' if mask else ''}.png")
                extent, centre = _render_view(scene, camera, low, high, look, up, path)
                entry["views"][view] = {"extent": round(extent, 3), "centre": [round(c, 3) for c in centre]}
                paths.append(path)
            _atlas(paths, os.path.join(OUT, f"{name}{'_mask' if mask else ''}.webp"))
            for path in paths:
                os.remove(path)
        manifest[name] = entry
        print(f"baked {name}: {entry['height']} m tall, {entry['radius']} m across", flush=True)
    with open(manifest_path, "w", encoding="utf-8") as file:
        json.dump(manifest, file, indent=1, sort_keys=True)
        file.write("\n")


if __name__ == "__main__":
    main()
