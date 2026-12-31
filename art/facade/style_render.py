"""Pictures the cyber city looks without a window.

style_dump.tscn writes each look's meshes and materials; this draws them on the
CPU with the arena and sky shaders copied line for line. Keep the two in step.
The player body's lighting is only approximate. Needs numpy (Blender's Python has it).

    python style_render.py <dump folder> <picture folder> [style ...]
"""
import base64, json, os, struct, sys, zlib
import numpy as np

W, H, SS = 1280, 720, 2
FOV, NEAR = 75.0, 0.05
# eye, target, body feet, body yaw in degrees (0 faces north, -Z)
VIEWS = {
    "spawn": ((1.8, 7.9, 43.8), (-1.2, 6.2, 10.0), (-0.9, 6.0, 37.6), 155),
    "street": ((-11.0, 1.65, 10.0), (-9.8, 3.6, -30.0), (-9.0, 0.0, 3.6), 200),
    "arcade": ((-26.6, 1.65, 10.5), (-24.9, 2.5, -8.0), (-26.1, 0.0, 4.6), 165),
    "overview": ((50.0, 44.0, 66.0), (-2.0, 0.0, 2.0), (0.0, 6.0, 36.0), 140),
}


def linear(c):
    c = np.asarray(c, np.float32)
    return np.where(c <= 0.04045, c / 12.92, ((np.maximum(c, 0) + 0.055) / 1.055) ** 2.4).astype(np.float32)


def srgb(c):
    c = np.clip(c, 0, 1)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055)


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def mix(a, b, t):
    return a + (b - a) * t


def fract(x):
    return x - np.floor(x)


def col(x):
    return np.asarray(x, np.float32)[..., None]


def normalize(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-9)


def vhash(x, y):
    a, b = fract(x * 0.1031), fract(y * 0.1030)
    d = a * (b + 33.33) + b * (a + 33.33)
    a, b = a + d, b + d
    return fract((a + b) * a)


def noise(x, y):
    ix, iy = np.floor(x), np.floor(y)
    fx, fy = x - ix, y - iy
    fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
    return mix(mix(vhash(ix, iy), vhash(ix + 1, iy), fx), mix(vhash(ix, iy + 1), vhash(ix + 1, iy + 1), fx), fy)


class Mesh:
    def __init__(self, data):
        at = np.array(data["at"], np.float64).reshape(3, 4)
        v = np.array(data["v"], np.float64)
        n = np.array(data["n"], np.float64)
        if "bones" in data:
            rows = np.array(data["bones"], np.float64)
            part = (np.array(data["uv2"])[:, 0] + 0.5).astype(int) * 3
            m = np.stack([rows[part], rows[part + 1], rows[part + 2]], 1)
            v = np.einsum("kij,kj->ki", m[:, :, :3], v) + m[:, :, 3]
            n = np.einsum("kij,kj->ki", m[:, :, :3], n)
        self.v = v @ at[:, :3].T + at[:, 3]
        self.n = normalize(n @ np.linalg.inv(at[:, :3]))
        count = len(v)
        self.c = np.array(data["c"], np.float64) if data["c"] else np.ones((count, 4))
        self.uv = np.array(data["uv"], np.float64) if data["uv"] else np.zeros((count, 2))
        self.uv2 = np.array(data["uv2"], np.float64) if data["uv2"] else np.zeros((count, 2))
        self.i = np.array(data["i"], np.int64).reshape(-1, 3)
        self.shader = data.get("shader", "body")
        self.color = data.get("color")

    def placed(self, feet, yaw):
        other = Mesh.__new__(Mesh)
        other.__dict__.update(self.__dict__)
        a = np.radians(yaw)
        turn = np.array([[np.cos(a), 0, np.sin(a)], [0, 1, 0], [-np.sin(a), 0, np.cos(a)]])
        other.v = self.v @ turn.T + np.array(feet)
        other.n = self.n @ turn.T
        return other


# Attribute columns: world 0:3, normal 3:6, color 6:10, uv 10:12, uv2 12:14.
def clip_near(tri):
    """Sutherland-Hodgman against z = -NEAR; rows are view xyz then attributes."""
    out = []
    for k in range(3):
        a, b = tri[k], tri[(k + 1) % 3]
        ina, inb = a[2] < -NEAR, b[2] < -NEAR
        if ina:
            out.append(a)
        if ina != inb:
            out.append(a + (b - a) * ((-NEAR - a[2]) / (b[2] - a[2])))
    return [np.stack([out[0], out[k], out[k + 1]]) for k in range(1, len(out) - 1)]


def raster(meshes, eye, basis):
    """Returns per pixel: triangle number (-1 sky), 1/depth, and the triangle planes."""
    w, h = W * SS, H * SS
    focal = h * 0.5 / np.tan(np.radians(FOV) * 0.5)
    ids = np.full((h, w), -1, np.int32)
    near = np.zeros((h, w), np.float64)
    planes, owner = [], []
    for number, mesh in enumerate(meshes):
        view = (mesh.v - eye) @ basis
        rows = np.concatenate([view, mesh.v, mesh.n, mesh.c, mesh.uv, mesh.uv2], 1)
        for index in mesh.i:
            tri = rows[index]
            z = tri[:, 2]
            if (z >= -NEAR).all():
                continue
            for piece in ([tri] if (z < -NEAR).all() else clip_near(tri)):
                inv = -1.0 / piece[:, 2]
                sx = w * 0.5 + piece[:, 0] * focal * inv
                sy = h * 0.5 - piece[:, 1] * focal * inv
                x0, x1 = max(int(np.floor(sx.min())), 0), min(int(np.ceil(sx.max())), w - 1)
                y0, y1 = max(int(np.floor(sy.min())), 0), min(int(np.ceil(sy.max())), h - 1)
                if x0 > x1 or y0 > y1:
                    continue
                m = np.array([sx, sy, np.ones(3)]).T
                det = np.linalg.det(m)
                if abs(det) < 1e-7:
                    continue
                solve = np.linalg.inv(m)
                px = np.arange(x0, x1 + 1) + 0.5
                py = np.arange(y0, y1 + 1)[:, None] + 0.5
                inside = True
                for k in range(3):
                    inside &= solve[0, k] * px + solve[1, k] * py + solve[2, k] >= -1e-7
                if not np.any(inside):
                    continue
                values = np.concatenate([inv[:, None], piece[:, 3:] * inv[:, None]], 1)
                plane = solve @ values  # 3 x 15: d/dx, d/dy, constant
                depth = plane[0, 0] * px + plane[1, 0] * py + plane[2, 0]
                win = inside & (depth > near[y0:y1 + 1, x0:x1 + 1])
                if not win.any():
                    continue
                near[y0:y1 + 1, x0:x1 + 1][win] = depth[win]
                ids[y0:y1 + 1, x0:x1 + 1][win] = len(planes)
                planes.append(plane)
                owner.append(number)
    return ids, near, np.array(planes), np.array(owner)


def attributes(plane, x, y):
    values = plane[:, 0] * x[:, None] + plane[:, 1] * y[:, None] + plane[:, 2]
    return (values[:, 1:] / values[:, :1]).astype(np.float32)


class Surface:
    def __init__(self, plane, x, y):
        a = attributes(plane, x, y)
        # fwidth, in pixels of the finished 1280 picture.
        self.d = np.abs(attributes(plane, x + SS, y) - a) + np.abs(attributes(plane, x, y + SS) - a)
        self.p, self.n = a[:, 0:3], a[:, 3:6]
        self.color, self.uv, self.uv2 = a[:, 6:10], a[:, 10:12], a[:, 12:14]

    def uv_width(self):
        return self.d[:, 10] + self.d[:, 11]


def edge_distance(s):
    u, v = s.uv[:, 0], s.uv[:, 1]
    return np.minimum(np.minimum(u, s.uv2[:, 0] - u), np.minimum(v, s.uv2[:, 1] - v))


def joints(s, spacing, width, px, wall):
    column = np.abs(fract(s.uv[:, 0] / spacing + 0.5) - 0.5) * spacing
    storey = np.abs(fract(s.p[:, 1] / 3.0 + 0.5) - 0.5) * 3.0
    return 1 - smooth(width, width + px, mix(column, np.minimum(column, storey), wall))


def wall_shader(name, s):
    n, u, v, height = s.n, s.uv[:, 0], s.uv[:, 1], s.p[:, 1]
    ink, px = s.color[:, :3], s.uv_width()
    up, down = np.maximum(n[:, 1], 0), np.minimum(n[:, 1], 0)
    wall = (np.abs(n[:, 1]) < 0.5).astype(np.float32)
    edge = edge_distance(s)
    if name == "metal":
        shade = 0.86 - 0.16 * n[:, 0] + 0.08 * n[:, 2] + 0.22 * up + 0.3 * down
        joint = joints(s, 4.0, 0.03, px, wall)
        frame = 1 - smooth(0.10, 0.10 + px, edge)
        lip = (1 - smooth(0.16, 0.16 + px, np.abs(v - 0.24))) * wall
        color = ink * col(shade * mix(0.82, 1.0, np.clip(height / 4.0, 0, 1)))
        color *= col(1 - 0.28 * joint)
        color = mix(color, ink * 1.45, col(frame * 0.6))
        stripe = mix(np.float32([0.95, 0.58, 0.22]), np.float32([0.08, 0.69, 0.51]), col(s.color[:, 3]))
        return mix(color, stripe, col(lip * 0.8))
    if name == "concrete":
        shade = 0.74 - 0.20 * n[:, 0] + 0.10 * n[:, 2] + 0.30 * up + 0.42 * down
        joint = joints(s, 3.0, 0.025, px, wall)
        board = np.abs(fract(height * 2.0 + 0.5) - 0.5) * 0.5
        close = wall * (1 - smooth(0.03, 0.14, px))
        seam = (1 - smooth(0.008, 0.008 + px, board)) * close
        tone = (vhash(np.floor(height * 2.0), np.floor(u / 3.0)) - 0.5) * wall
        spot = noise(u * 2.3, v * mix(2.3, 0.45, wall))
        streak = smooth(0.48, 0.90, spot) * (1 - smooth(0.2, 3.2, v)) * wall
        blot = smooth(0.66, 0.92, spot)
        grime = (1 - smooth(0.0, 0.35 + spot * 0.9, height)) * wall
        chipped = np.minimum(np.minimum(u, s.uv2[:, 0] - u), v)
        chip = 0.02 + 0.08 * smooth(0.55, 0.85, spot)
        wear = 1 - smooth(chip, chip + px, chipped)
        color = ink * col(shade * (1 + 0.11 * tone))
        color *= col(1 - 0.36 * joint - 0.20 * seam)
        color *= col(1 - 0.44 * streak - 0.20 * blot - 0.55 * grime)
        return mix(color, ink * 1.35 * col(shade), col(wear * 0.55))
    if name == "grid":
        shade = 0.90 - 0.30 * n[:, 0] + 0.15 * n[:, 2] + 0.60 * up
        joint = joints(s, 4.0, 0.012, px, wall)
        line = 1 - smooth(0.045, 0.045 + px, edge)
        spill = 1.0 / (1.0 + edge * edge * 30.0)
        glow = mix(np.float32([0.90, 0.02, 0.62]), np.float32([0.0, 0.72, 0.90]), col(s.color[:, 3]))
        foot = np.maximum(0, 1 - height / 3.2) * wall
        color = ink * col(shade) + glow * col(joint * 0.07 + spill * 0.16)
        color += mix(np.float32([0.10, 0.11, 0.21]), glow * 0.22, 0.35) * col(foot * foot)
        color += np.float32([0.028, 0.034, 0.066]) * col(up) + np.float32([0.006, 0.008, 0.018]) * col(wall)
        return mix(color, glow, col(line))
    raise ValueError(name)


def contact(scene, qx, qz):
    size, span = scene["contacts"]["size"], scene["contacts"]["span"]
    image = scene["image"]
    x = np.clip((qx / span + 0.5) * size - 0.5, 0, size - 1.001)
    y = np.clip((qz / span + 0.5) * size - 0.5, 0, size - 1.001)
    ix, iy = x.astype(int), y.astype(int)
    fx, fy = x - ix, y - iy
    return mix(mix(image[iy, ix], image[iy, ix + 1], fx), mix(image[iy + 1, ix], image[iy + 1, ix + 1], fx), fy)


def ground_shader(name, s, scene):
    x, z = s.p[:, 0], s.p[:, 2]
    span = scene["contacts"]["span"]
    px = s.d[:, 0] + s.d[:, 2]
    sx = np.abs(fract(x / 4.0 + 0.5) - 0.5) * 4.0
    sz = np.abs(fract(z / 4.0 + 0.5) - 0.5) * 4.0
    seam = 1 - smooth(0.02, 0.02 + px, np.minimum(sx, sz))
    ax, az = np.abs(np.mod(x, 20.0) - 10.0), np.abs(np.mod(z, 20.0) - 10.0)
    close = np.minimum(ax, az)
    inside = (np.maximum(np.abs(x), np.abs(z)) <= span * 0.5 - 4.0).astype(np.float32)
    dark, light = scene["paving"].get("contact_dark", 0.55), scene["paving"].get("open_light", 1.08)
    shade = mix(dark, light, contact(scene, x, z))
    if name == "plaza":
        line = 1 - smooth(0.06, 0.06 + px, close)
        color = np.float32([0.146, 0.172, 0.187]) * col(1 - seam * 0.35)
        color = color + col(line * inside) * np.float32([0.04, 0.17, 0.13])
    else:
        look = scene["paving"]
        base, ink = np.float32(look["base"]), np.float32(look["line_ink"])
        line = 1 - smooth(0.08, 0.08 + px, close)
        along = np.where(ax < az, z, x)
        line = line * mix(1.0, (fract(along / 3.0) >= 0.5).astype(np.float32), look["dash"])
        spot = noise(x * 0.7, z * 0.7)
        color = base * col(1 - look["stain"] * smooth(0.50, 0.85, spot))
        color *= col(1 - seam * max(look["seam_dark"], 0.0))
        color += ink * col(seam * max(-look["seam_dark"], 0.0) * 0.045)
        color += ink * col(look["glow"] * inside * 0.12 / (1.0 + close * close * 6.0))
        color = mix(color, ink, col(line * inside * (1 - 0.45 * spot * look["stain"])))
    color = color * col(shade)
    return mix(color * 0.55, color, col(inside))


def sky_shader(scene, d):
    name, look = scene["sky"]["shader"], scene["sky"]["set"]
    x, y, z = d[:, 0], d[:, 1], d[:, 2]
    height = np.maximum(y, 0)
    if name == "dusk":
        west = np.maximum(0, d @ normalize(np.float32([-0.83, 0.05, -0.56]))) ** 5
        horizon = mix(np.float32([0.13, 0.22, 0.27]), np.float32([0.53, 0.30, 0.17]), col(west))
        light = mix(horizon, np.float32([0.037, 0.072, 0.134]), col(smooth(0.015, 0.78, height)))
        line = 0.5 + 0.5 * np.sin(y * 83.0 + np.sin(x * 11.0 + z * 9.0) * 1.5)
        cloud = smooth(0.57, 0.96, line) * (1 - smooth(0.10, 0.58, height))
        light = light * col(1 - 0.106 * cloud)
        sun = smooth(0.99920, 0.99944, d @ normalize(np.float32([-0.83, 0.099, -0.56])))
        return light + np.float32([0.79, 0.47, 0.21]) * col(sun)
    light = mix(np.float32(look["horizon"]), np.float32(look["zenith"]), col(smooth(0.015, 0.70, height)))
    band = 0.5 + 0.5 * np.sin(y * 47.0 + np.sin(x * 7.0 + z * 5.0) * 2.0)
    light = light * col(1 - look["cloud"] * smooth(0.45, 0.95, band) * (1 - smooth(0.10, 0.70, height)))
    cell = np.floor(d * 330.0)
    pick = fract(np.sin(cell @ np.float32([12.9898, 78.233, 37.719])) * 43758.5453)
    light = light + col(0.55 * look["stars"] * (pick >= 0.9975) * smooth(0.04, 0.20, height))
    disc = np.float32(look["sun_disc"])
    sun = smooth(0.9988, 0.9993, d @ normalize(np.float32([-0.83, 0.16, -0.54])))
    return mix(light, disc, col(sun * (disc[0] >= 0.001)))


def body_shader(s, scene, paint, eye):
    """body.gdshader's colours and finishes under a plain ambient + sun + gloss light."""
    n = normalize(s.n)
    to_eye = normalize(np.float32(eye) - s.p)
    facing = np.clip((n * to_eye).sum(1), 0, 1)
    r, code, b = s.color[:, 0], s.color[:, 1], s.color[:, 2]
    armor = (code >= 0.9) * 1.0
    plate = (code >= 0.7) - armor
    accent = (code >= 0.5) - armor - plate
    steel = (code >= 0.3) - armor - plate - accent
    mech = (code >= 0.1) - armor - plate - accent - steel
    line = 1.0 - (code >= 0.1)
    glow = (r >= 0.5) * 1.0
    distance = np.linalg.norm(np.float32(eye) - s.p, axis=1)
    far = smooth(7.0, 28.0, distance)
    edge = b * paint["edge_gain"] * (1 - 0.7 * far) * smooth(0.10, 0.50, facing)
    base = 0
    for key, share in (("armor_color", armor), ("plate_color", plate), ("accent_color", accent),
                       ("steel_color", steel), ("mech_color", mech), ("line_color", line * (1 - 0.8 * far))):
        base = base + linear(paint[key]) * col(share)
    base = mix(base, linear(paint["edge_color"]), col(edge))
    albedo = base * col(1 - glow)
    metal = col(mix(paint["armor_metal"] * (armor + plate + accent) + 0.85 * steel, 0.6, edge) * (1 - glow))
    sun = linear(scene["sun"]) * scene["sun_energy"]
    ambient = linear(scene["ambient"]) * scene["ambient_energy"]
    toward = normalize(np.float32(scene["sun_toward"]))
    facing_sun = np.maximum(n @ toward, 0)
    half = normalize(toward + to_eye)
    gloss = np.maximum((n * half).sum(1), 0) ** 24 * facing_sun
    f0 = mix(np.float32([0.04] * 3), albedo, metal)
    color = albedo * (1 - metal) * (ambient + sun * col(facing_sun))
    color += f0 * (sun * col(gloss * 3.0) + ambient * col(1.0 + 2.0 * (1 - facing) ** 5))
    rim = (1 - facing) ** 3.5 * (1 - b)
    color += linear(paint["glow_color"]) * col(paint["glow_energy"] * glow)
    color += linear(paint["edge_color"]) * col(rim * paint["rim_gain"] * (armor + plate + accent))
    return color.astype(np.float32)


def fogged(color, distance, scene):
    amount = smooth(scene["fog_begin"], scene["fog_end"], distance) ** scene["fog_curve"] * scene["fog_density"]
    return mix(color, linear(scene["fog"]), col(amount))


def render(scene, body, view):
    eye, target, feet, yaw = VIEWS[view]
    eye = np.array(eye)
    back = normalize(eye - np.array(target))
    right = normalize(np.cross([0, 1, 0], back))
    basis = np.stack([right, np.cross(back, right), back], 1)
    meshes = scene["objects"] + [part.placed(feet, yaw) for part in body["meshes"]]
    ids, near, planes, owner = raster(meshes, eye, basis)
    h, w = ids.shape
    image = np.zeros((h, w, 3), np.float32)

    sy, sx = np.nonzero(ids < 0)
    focal = h * 0.5 / np.tan(np.radians(FOV) * 0.5)
    ray = np.stack([(sx + 0.5 - w * 0.5) / focal, -(sy + 0.5 - h * 0.5) / focal, -np.ones(len(sx))], 1)
    image[sy, sx] = sky_shader(scene, normalize(ray @ basis.T).astype(np.float32))

    who = np.where(ids >= 0, owner[np.maximum(ids, 0)], -1)
    for number, mesh in enumerate(meshes):
        sy, sx = np.nonzero(who == number)
        for start in range(0, len(sx), 400000):
            y, x = sy[start:start + 400000], sx[start:start + 400000]
            s = Surface(planes[ids[y, x]], x + 0.5, y + 0.5)
            distance = np.linalg.norm(s.p - np.float32(eye), axis=1)
            if mesh.shader == "body":
                color = body_shader(s, scene, body["paint"], eye)
            elif mesh.shader == "flat":
                color = np.broadcast_to(linear(mesh.color), (len(x), 3))
            elif mesh.shader in ("plaza", "paving"):
                color = ground_shader(mesh.shader, s, scene)
            else:
                color = wall_shader(mesh.shader, s)
            image[y, x] = fogged(color, distance, scene)

    out = srgb(image)
    # The opponent's outline: 4.8 px at 1080 lines, only where the body shows.
    mask = who >= len(scene["objects"])
    if mask.any():
        reach = int(round(4.8 * h / 1080))
        ys, xs = np.nonzero(mask)
        y0, y1 = max(ys.min() - reach, 0), min(ys.max() + reach + 1, h)
        x0, x1 = max(xs.min() - reach, 0), min(xs.max() + reach + 1, w)
        own = np.where(mask, near, 0)
        spread = np.zeros_like(near)
        for dy in range(-reach, reach + 1):
            for dx in range(-reach, reach + 1):
                if dx * dx + dy * dy <= reach * reach:
                    spread[y0:y1, x0:x1] = np.maximum(spread[y0:y1, x0:x1], np.roll(own, (dy, dx), (0, 1))[y0:y1, x0:x1])
        body_depth = 1.0 / np.maximum(spread, 1e-9)
        ring = (spread > 0) & ~mask & (1.0 / np.maximum(near, 1e-9) >= body_depth - 0.5)
        out[ring] = (0.93, 0.04, 0.03)
    out = out.reshape(H, SS, W, SS, 3).mean((1, 3))
    return (out * 255 + 0.5).astype(np.uint8)


def save_png(path, pixels):
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data))
    rows = b"".join(b"\0" + row.tobytes() for row in pixels)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", W, H, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(rows, 6)) + chunk(b"IEND", b""))


def main():
    dump, pictures = sys.argv[1], sys.argv[2]
    load = lambda name: json.load(open(os.path.join(dump, name + ".json")))
    body = load("body")
    body["meshes"] = [Mesh(part) for part in body["parts"]]
    letters = {"dusk": "A", "concrete": "B", "grid": "D", "grid_map": "D_newmap"}
    for style in sys.argv[3:] or ["concrete", "grid"]:
        scene = load(style)
        scene["objects"] = [Mesh(m) for m in scene["meshes"]]
        size = scene["contacts"]["size"]
        data = base64.b64decode(scene["contacts"]["bytes"])
        scene["image"] = np.frombuffer(data, np.uint8).reshape(size, size).astype(np.float32) / 255
        for view in VIEWS:
            path = os.path.join(pictures, "style_%s_%s.png" % (letters[style], view))
            save_png(path, render(scene, body, view))
            print("Saved", path, flush=True)


if __name__ == "__main__":
    main()
