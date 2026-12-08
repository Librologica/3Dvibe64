"""Compile optional native Mode 6 point lights, cones and planar shadows.

Required Notice: 3Dvibe64. PolyForm Noncommercial 1.0.0.
"""
import argparse
import itertools
import json
import math
from pathlib import Path
import random
import re

from legacy_plus_exact import block, constant

ROOT = Path(__file__).parent


def fail(message):
    raise ValueError(f"DYNAMIC_LIGHTING: {message}")


def integer(value, low, high, name):
    if type(value) is not int or not low <= value <= high:
        fail(f"{name} must be an integer in {low}..{high}")
    return value


def triple(value, low, high, name):
    if not isinstance(value, list) or len(value) != 3:
        fail(f"{name} requires three coordinates")
    return [integer(v, low, high, name) for v in value]


def prepare(scene):
    cfg = scene.get("dynamicLighting")
    allowed = {"position", "endPosition", "stepTicks", "range", "strength", "ambient",
               "shadows", "casters", "spot", "volumetric", "fadeGroups"}
    if not isinstance(cfg, dict) or set(cfg)-allowed:
        fail("expected a dynamicLighting object with supported fields")
    if any(key in scene for key in ("animatedMeshes", "runtimeScene", "timeline", "lights", "graphicEffect")):
        fail("requires static scene geometry and its own light source")
    objects = scene.get("objects")
    if not isinstance(objects, list) or len(objects) != 1:
        fail("requires one static world mesh instance")
    obj = objects[0]
    for key in ("position", "rotation", "velocity", "angularVelocity"):
        if obj.get(key, [0, 0, 0]) != [0, 0, 0]:
            fail(f"world instance {key} must be [0,0,0]")
    if obj.get("scale", 1) != 1 or obj.get("visible", True) is not True:
        fail("world instance must be visible and have unit scale")
    if scene.get("world", {}).get("grounds"):
        fail("world grounds must be mesh geometry in this profile")
    if scene.get("axisConvention") not in ("engine-y-up", "world-z-up"):
        fail("set axisConvention explicitly")
    def axes(vector):
        x,y,z = vector
        return [x,z,y] if scene["axisConvention"] == "world-z-up" else [x,y,z]

    spot = cfg.get("spot")
    camera = False
    direction = [0, 0, 64]
    angle = 45
    if "spot" in cfg:
        if not isinstance(spot, dict) or set(spot)-{"direction","halfAngle","attach"}:
            fail("spot requires direction/halfAngle/attach fields")
        angle = integer(spot.get("halfAngle",45), 10, 70, "spot.halfAngle")
        mount = spot.get("attach","world")
        if mount not in ("world", "camera"):
            fail("spot.attach must be world or camera")
        camera = mount == "camera"
        if camera:
            if any(k in cfg for k in ("position","endPosition","stepTicks")) or "direction" in spot:
                fail("camera-attached spot owns position and direction")
        else:
            vec = axes(triple(spot.get("direction",[0,0,1] if scene["axisConvention"]=="engine-y-up" else [0,1,0]),
                              -127,127,"spot.direction"))
            length = math.hypot(*vec)
            if not length:
                fail("spot.direction must be nonzero")
            direction = [round(64*v/length) for v in vec]
    first = axes(triple(cfg.get("position",[0,0,0]),-64,63,"position"))
    last = axes(triple(cfg.get("endPosition",cfg.get("position",[0,0,0])),-64,63,"endPosition"))
    if "stepTicks" in cfg and first == last:
        fail("stepTicks requires two distinct light positions")
    steps = max(abs(a-b) for a,b in zip(first,last))
    path = [first]
    if steps:
        path = [[round(a+(b-a)*t/steps) for a,b in zip(first,last)] for t in range(steps+1)]
        path += path[-2:0:-1]
    shadows, volume = (cfg.get(key,False) for key in ("shadows","volumetric"))
    if type(shadows) is not bool or type(volume) is not bool:
        fail("shadows and volumetric must be boolean")
    casters = cfg.get("casters")
    if "casters" in cfg and (not shadows or not isinstance(casters,list) or
            any(type(v) is not int or v<0 for v in casters) or len(set(casters))!=len(casters)):
        fail("casters requires shadows and distinct zero-based face indices")
    groups=[]
    taken=set()
    declared=cfg.get("fadeGroups",[])
    if not isinstance(declared,list) or len(declared)>15:
        fail("fadeGroups supports up to 15 groups")
    for group in declared:
        if not isinstance(group,dict) or set(group)-{"faces","origin","structural"}:
            fail("fadeGroups requires objects with faces, origin and optional structural")
        faces=group.get("faces")
        if not isinstance(faces,list) or not faces or any(type(i) is not int or i<0 for i in faces):
            fail("fade group faces must contain non-negative integer indices")
        if len(set(faces))!=len(faces) or taken.intersection(faces):
            fail("each face can belong to at most one fade group")
        taken.update(faces)
        structural=group.get("structural",False)
        if type(structural) is not bool:
            fail("fade group structural must be boolean")
        groups.append(dict(faces=faces,origin=axes(triple(group.get("origin"),-64,63,"fadeGroups.origin")),
                           structural=structural))
    return dict(path=path, step=integer(cfg.get("stepTicks",3),1,255,"stepTicks"),
                range=integer(cfg.get("range",96),8,127,"range"),
                strength=integer(cfg.get("strength",32),1,32,"strength"),
                ambient=integer(cfg.get("ambient",0),0,16,"ambient"),
                shadows=shadows, volume=volume, spot="spot" in cfg,
                camera=camera, direction=direction, halfAngle=angle, casters=casters, groups=groups)


def replace(source, old, new):
    if source.count(old)!=1:
        fail(f"native hook mismatch at {old.splitlines()[0]}")
    return source.replace(old,new,1)


def cut(source, first, last, insertion):
    a=source.index(first)
    b=source.index(last,a)
    return source[:a]+insertion+source[b:]


def table(source, name):
    match=re.search(rf"(?m)^{name}:\n((?: +\.byte[^\n]*\n)+)",source)
    if not match:
        fail(f"native table {name} missing")
    return [int(n,16) for n in re.findall(r"\$([a-fA-F0-9]{2})\b",match[1])]


def signed(byte):
    return byte-256 if byte>=128 else byte


def data(name, values):
    seq=list(values)
    return name+":\n"+"\n".join(" .byte "+",".join(f"${b&255:02x}" for b in seq[i:i+16])
                                  for i in range(0,len(seq),16))+"\n"


def shadows_data(source, cfg):
    coords=[table(source,a+"coord") for a in "xyz"]
    vertices=[tuple(signed(axis[i])+64 for axis,i in zip(coords,idx))
              for idx in zip(*(table(source,"vert_"+a+"i") for a in "xyz"),strict=True)]
    if any(not 0<=value<128 for point in vertices for value in point):
        fail("mesh vertices must fit -64..63 on each native axis")
    faces=list(zip(*(table(source,f"face{i}") for i in range(4)),strict=True))
    bounds=[]
    headers=[]
    for ids in faces:
        points={vertices[i] for i in ids}
        lo,hi=tuple(map(min,zip(*points))),tuple(map(max,zip(*points)))
        flat=[i for i in range(3) if lo[i]==hi[i]]
        if len(points)!=4 or len(flat)!=1 or points!=set(itertools.product(*(set((a,b)) for a,b in zip(lo,hi)))):
            fail("shadows require axis-aligned rectangular quads")
        axis=flat[0]
        u,v=(axis+1)%3,(axis+2)%3
        corner=list(lo)
        corners=[ids[next(i for i,idx in enumerate(ids) if vertices[idx]==lo)]]
        for tangent in (u,v):
            corner[tangent]=hi[tangent]
            corners.append(ids[next(i for i,idx in enumerate(ids) if vertices[idx]==tuple(corner))])
            corner[tangent]=lo[tangent]
        headers.append([*corners,axis])
        bounds.append((lo,hi,axis))
    casters=list(range(len(faces))) if cfg["casters"] is None else cfg["casters"]
    if not casters or max(casters)>=len(faces) or len(faces)>100 or len(casters)>126 or len(vertices)>246:
        fail("requires 1..100 rectangles, at least one valid caster and at most 246 vertices")
    records=[]
    for i,((lo,hi,_),head) in enumerate(zip(bounds,headers,strict=True)):
        jobs=[]
        for j,k in enumerate(casters):
            low,high,axis=bounds[k]
            if k!=i and (lo[axis]!=hi[axis] or lo[axis]!=low[axis]):
                jobs.append(j)
        records.append([*head,*jobs,255])
    codes={}
    keys=[]
    maps=[]
    for i,row in enumerate(records):
        name=f"dl_receiver_{i}"
        key=keys[-1] if keys and row==records[i-1] else name
        if key==name:
            codes[name]=data(name,row)
        keys.append(key)
    for n,sign in (("lo","<"),("hi",">")):
        maps.append(f"sh_receiver_{n}: .byte "+",".join(sign+k for k in keys)+"\n")
    flags=[]
    depths=[]
    limits=[[],[],[],[]]
    for i in casters:
        lo,hi,axis=bounds[i]
        flags.append(axis)
        depths.append(lo[axis])
        u,v=(axis+1)%3,(axis+2)%3
        for row,value in zip(limits,(lo[u],hi[u],lo[v],hi[v])):
            row.append(value)
    names=[f"dl_caster_bound_{i}" for i in range(4)]
    for n,sign in (("lo","<"),("hi",">")):
        maps.append(f"sh_cast_bounds_{n}: .byte "+",".join(sign+k for k in names)+"\n")
    maps += [data("sh_caster_flags",flags),data("sh_caster_depth",depths)]
    maps += [data(name,row) for name,row in zip(names,limits)]
    if cfg["groups"]:
        different={i:idx for idx,g in enumerate(cfg["groups"],1) if not g["structural"] for i in g["faces"]}
        maps.append(data("dl_caster_fade",(different.get(i,0) for i in casters)))
    return codes, "".join(maps)


def integrate_shadows(source, cfg):
    records, lists=shadows_data(source,cfg)
    source=replace(source,"near_get_face_vertex:\n", """near_get_face_vertex:
 lda dl_shadow_active
 beq dl_regular_vertex
 lda dl_shadow_polygon,x
 rts
dl_regular_vertex:
""")
    a,b=source.index("near_append_current_vertex:\n"),source.index("near_project_intersection:\n")
    body=replace(source[a:b]," ldy clip_a_count\n lda pxrawlo,x\n",
        " ldy clip_a_count\n lda dl_shadow_active\n bne dl_shadow_near\n lda pxrawlo,x\n")
    body=body.replace(" lda gouraud_vshade0,x\n"," jsr dl_shadow_shade\n")
    anchor=".if EXPLORER_NEAR_POLY != 0 || CAMERA_PLANE_CLIP_PROFILE != 0\n ldx clip_cur_idx\n"
    body=replace(body,anchor,"dl_shadow_near:\n"+anchor)
    source=source[:a]+body+source[b:]
    for axis in "xyz":
        for part in ("lo","hi"):
            label=f"lpn_{axis}{part}: .fill VERT_COUNT,0"
            source=replace(source,label,label.replace("VERT_COUNT","SHADOW_STRIDE"))
    # These nine validity flags are reachable from the shadow near clipper.
    source=replace(source,"x_m00 = projdone + VERT_COUNT","x_m00 = projdone + SHADOW_STRIDE")
    source=replace(source," jsr draw_loaded_face_gouraud\n jmp ddb_after_draw\n",
                   " jsr draw_loaded_face_gouraud\n jsr dl_surface_shadows\n jmp ddb_after_draw\n")
    source=replace(source," jsr lps_to_pixels\n jsr clip_poly_compact_screen_a",
                   " lda dl_shadow_active\n bne dl_keep_q4\n jsr lps_to_pixels\n jsr clip_poly_compact_screen_a")
    source=replace(source," lda clip_a_count\n beq clpx_empty\n rts\n\nclip_poly_compact_screen_a:",
                   " lda clip_a_count\n beq clpx_empty\ndl_keep_q4:\n rts\n\nclip_poly_compact_screen_a:")
    source=cut(source,"load_clip_poly_fan_triangle:\n",".if DIRECT_CONVEX_FAN_FILL",
               "draw_clip_poly_solid_a:\ndraw_clip_poly_solid_b:\ndraw_clip_poly_pattern_a:\n"
               "draw_clip_poly_pattern_b:\ndraw_clip_poly_gouraud:\n jmp dl_draw_clipped_gouraud\n.endif\n\n")
    kernel=(ROOT/"dynamic-shadow-math.asm").read_text(encoding="ascii")
    source=cut(source,"lpn_mul_nearest:\n","lpn_xlo: .fill",kernel)
    source=replace(source,"lps_ratio_fraction:\n ldx #16","lps_ratio_fraction:\n ldy clip_den16_hi\n"
                   " beq lpn_ratio_compact\n lda clip_den16_lo\n beq lpn_ratio_compact\n ldx #16")

    text=(ROOT/"dynamic-shadows.asm").read_text(encoding="ascii")
    text=replace(text,"dl_surface_shadows:\n ldx sortj\n", """dl_surface_shadows:
 lda dl_light_valid
 beq sh_surface_done
 ldx sortj
.if DL_GROUP_FADE
 ldy dl_face_group,x
 lda dl_fade_levels,y
 beq sh_surface_done
.endif
""")
    definitions="""SHADOW_STRIDE = VERT_COUNT+9
SH_REC_AXIS_U = 12
SH_REC_AXIS_V = 13
SH_REC_LEN_U = 14
SH_REC_LEN_V = 15
SH_REC_NEAR = 16
SH_REC_VERTEX_U = 17
SH_REC_VERTEX_V = 18
SH_REC_SIZE = 19
SH_REC_PACKED_SIZE = 4
"""
    delimiters=("sh_distance:", "sh_project_polygon:", "shadow_fill_receiver:", "sh_axis_b:")
    sections=[0,*map(text.index,delimiters),len(text)]
    for i,(start,end) in enumerate(zip(sections,sections[1:])):
        source+=block(f"dynamic_shadow_{i}",text[start:end])
    chunks=[]
    payload=""
    size=0
    for row in records.values():
        length=row.count("$")
        if size+length>320:
            chunks.append(payload)
            payload=""
            size=0
        payload+=row
        size+=length
    chunks.append(payload)
    for i,chunk in enumerate(chunks):
        source+=block(f"dynamic_receiver_records_{i}",chunk)
    return source+definitions+block("dynamic_shadow_lists","""dl_caster_visible:
.if DL_GROUP_FADE
 ldy dl_caster_fade,x
 lda dl_fade_levels,y
 cmp #1
.else
 sec
.endif
 rts
"""+lists)


def group_data(source,cfg):
    n=constant(source,"FACE_COUNT")
    group_by_face=[0]*n
    for index,group in enumerate(cfg["groups"],1):
        for face in group["faces"]:
            if face>=n:
                fail("fade group face index is outside the compiled mesh")
            group_by_face[face]=index
    coords=[(0,0,0)]+[group["origin"] for group in cfg["groups"]]
    return (data("dl_face_group",group_by_face)+
            f"DL_FADE_GROUPS = {len(coords)}\ndl_fade_levels: .fill DL_FADE_GROUPS,16\n"+
            "dl_group_frac: .fill DL_FADE_GROUPS,0\n"+
            "".join(data("dl_group_"+axis,points) for axis,points in zip("xyz",zip(*coords)))+
            data("dl_group_zext",(255 if g[2]<0 else 0 for g in coords))+
            "dl_group_fields: .word dl_group_frac,dl_group_x,dl_group_x,dl_group_frac,dl_group_y,dl_group_y,"
            "dl_group_frac,dl_group_z,dl_group_zext\n")


def connect_distance_fade(source, parts):
    """Use the ordinary legacy classifier and Bayer writer for world groups."""
    if "DL_GROUP_FADE = 1" not in source:
        return source,parts
    source=replace(source,"render_frame_begin:\n","render_frame_begin:\n jsr dl_classify_groups\n")
    control=parts["distance_math"]
    control=replace(control," jsr df_classify\n ldx objidx"," jsr df_reset\n ldx objidx")
    control=cut(control,"df_face_level:\n","df_vectors:\n", """df_face_level:
 php
 pha
 txa
 pha
 ldx dl_face_group,y
 lda dl_fade_levels,x
 jsr df_set_level
 pla
 tax
 pla
 plp
 rts
""")
    control=control.replace("lda df_obj_fields", "lda dl_group_fields")
    control=replace(control," ldy objidx\n jsr df_fetch"," ldy dl_fade_group\n jsr df_fetch")
    parts["distance_math"]=control
    parts["distance_scene_groups"]="""dl_classify_groups:
 lda #1
 sta dl_fade_group
dl_classify_next:
 jsr df_classify
 ldx dl_fade_group
 lda df_level
 sta dl_fade_levels,x
 inc dl_fade_group
 lda dl_fade_group
 cmp #DL_FADE_GROUPS
 bne dl_classify_next
 jmp df_reset
dl_fade_group: .byte 0
"""
    return source,parts


def integrate_volume(source, cfg):
    if "ENGINE_CIRCLE_SPHERES = 1" not in source:
        from sphere_impostors import install
        start="\n; Plus allocation block er_sphere_world\n"
        sphere=install(source)
        world=sphere[sphere.index(start):sphere.index("\n; Plus allocation block er_sphere_project\n")]
        world=cut(world,"er_sphere_draw_world:\n","er_sphere_world_to_camera:\n","")
        source+=world+block("dust_projection_state","".join(f"er_sphere_camera_{axis}: .word 0\n"
                      for axis in "xyz")+"er_sphere_valid: .byte 0\ner_sphere_status: .byte 0\n")
    source=replace(source,"draw_depth_buckets:\n","draw_depth_buckets:\n jsr dl_volume_prepare\n")
    source=replace(source,"ddb_bucket:\n stx sorti\n","ddb_bucket:\n stx sorti\n jsr dl_volume_bucket\n ldx sorti\n")
    radius=min(cfg["range"]//2,32)
    points=set()
    rng=random.Random(6510)
    for _ in range(4096):
        point=tuple(rng.randrange(-radius,radius+1) for _ in range(3))
        distance=math.hypot(*point)
        if not 2<distance<=radius:
            continue
        if cfg["spot"] and not cfg["camera"]:
            projected=sum(a*b for a,b in zip(point,cfg["direction"]))
            if projected<64*distance*math.cos(math.radians(cfg["halfAngle"])):
                continue
        points.add(point)
        if len(points)>=(64 if cfg["camera"] else 40):
            break
    if not points:
        fail("range and cone are too small to contain volumetric samples")
    table_code="".join(data("dl_dust_d"+axis,values) for axis,values in zip("xyz",zip(*sorted(points))))
    volume=(ROOT/"dynamic-volume.asm").read_text(encoding="ascii")
    return source+f"\nDL_DUST_COUNT = {len(points)}\n"+block("dynamic_volume",volume)+block("dynamic_volume_samples",table_code)


def emit(source, cfg):
    for key,value in (("GRAPHICS_MODE",6),("SCENE_OBJECT_COUNT",1),("MESH_SOURCE_SHARING_RUNTIME",0),
                      ("GOURAUD_MODE6",1),("STANDARD_PROJECT_VERTEX",0),("EXPLORER_NEAR_POLY",1)):
        if constant(source,key)!=value:
            fail(f"unsupported renderer setting {key}")
    xyz=[table(source,a+"coord") for a in "xyz"]
    if any(not -64<=signed(v)<=63 for row in xyz for v in row):
        fail("native vertices must fit -64..63")
    normals=[]
    for vector in zip(*(table(source,"gouraud_normal_"+c) for c in "xyz"),strict=True):
        dirs=[i for i,value in enumerate(vector) if value]
        if len(dirs)!=1:
            fail("requires axis-aligned hard normals (creaseAngle: 0)")
        i=dirs[0]
        normals.append(i|(0x80 if vector[i]>=128 else 0))
    source=cut(source,"gouraud_update_object_shades:\n","gous_done:\n rts\n",
               "gouraud_update_object_shades:\n jmp dl_update_shades\n")
    for name in ("gouraud_normal_x","gouraud_normal_y","gouraud_normal_z",
                 "gouraud_center_dot_lo","gouraud_center_dot_hi","gouraud_level_ptr_lo",
                 "gouraud_level_ptr_hi",*(f"gouraud_level_{i}" for i in range(11))):
        if len(re.findall(r"\b"+name+r"\b",source))==1:
            source=re.sub(rf"(?m)^{name}:\n(?: +\.byte[^\n]*\n)+","",source)
    source=replace(source,"render_frame_begin:\n","render_frame_begin:\n jsr dl_prepare\n")
    source=replace(source,"advance_sim_tick:\n","advance_sim_tick:\n jsr dl_tick\n")
    # Install the RAM vectors before banking out KERNAL. VIC and CIA
    # registers remain mapped. Only the optional lighting blocks use high RAM.
    source=replace(source," lda #<raster_irq\n sta $0314\n lda #>raster_irq\n sta $0315\n",""" lda #<dl_raster_irq
 sta $fffe
 lda #>dl_raster_irq
 sta $ffff
 lda #<dl_nmi
 sta $fffa
 lda #>dl_nmi
 sta $fffb
 lda #$35
 sta $01
""")
    if " jmp $ea81\n" not in source:
        fail("native IRQ return hook missing")
    source=source.replace(" jmp $ea81\n"," jmp dl_return_irq\n")
    cfg_values=dict(PATH_COUNT=len(cfg["path"]),STEP_TICKS=cfg["step"],RANGE=cfg["range"],
                    AMBIENT=cfg["ambient"],CAMERA=int(cfg["camera"]),SPOT=int(cfg["spot"]),
                    GROUP_FADE=int(bool(cfg["groups"])))
    source="DL_NATIVE_LIGHTING = 1\n"+"".join(f"DL_{k} = {v}\n" for k,v in cfg_values.items())+source
    source+=block("lighting_irq","""dl_raster_irq:
 pha
 txa
 pha
 tya
 pha
 jmp raster_irq
dl_return_irq:
 pla
 tay
 pla
 tax
 pla
 rti
dl_nmi:
 pha
 lda $dd0d
 pla
 rti
""")
    runtime=(ROOT/"dynamic-light.asm").read_text(encoding="ascii")
    values=[]
    values.append(data("dl_normal",normals))
    strength=cfg["strength"]/32
    values.append(data("dl_falloff", (min(64,round(strength*4096/max(8,d)*(1-d/cfg["range"])))
                                     for d in range(cfg["range"]))))
    if len(cfg["path"])>1:
        values.extend(data("dl_path_"+axis, points) for axis,points in zip("xyz",zip(*cfg["path"])))
    if cfg["spot"]:
        scale=1/math.cos(math.radians(cfg["halfAngle"]))**2
        values += [data("dl_cone_"+part, (min(65535,int(d*d*scale))>>shift for d in range(128)))
                   for part,shift in (("lo",0),("hi",8))]
    values.append(data("dl_position",cfg["path"][0]))
    values.append(data("dl_direction",cfg["direction"]))
    if cfg["groups"]:
        values.append(group_data(source,cfg))
    if cfg["shadows"]:
        source=integrate_shadows(source,cfg)
    else:
        runtime+="\nsh_lamp: .fill 3,0\n"
    source+=block("dynamic_light_runtime",runtime)
    source+=block("dynamic_light_values","".join(values))
    if cfg["volume"]:
        source=integrate_volume(source,cfg)
    return source


if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("action",choices=("prepare","emit"))
    p.add_argument("file",type=Path)
    p.add_argument("plan",type=Path)
    p.add_argument("--fade",choices=("off","dither"),default="off")
    args=p.parse_args()
    if args.action=="prepare":
        args.plan.parent.mkdir(parents=True,exist_ok=True)
        args.plan.write_text(json.dumps(prepare(json.loads(args.file.read_text(encoding="utf-8-sig"))),indent=2))
    else:
        cfg=json.loads(args.plan.read_text())
        if cfg["groups"] and args.fade!="dither":
            fail("fadeGroups requires Distance Fade dither")
        args.file.write_text(emit(args.file.read_text(encoding="utf-8-sig"),cfg),encoding="ascii")
