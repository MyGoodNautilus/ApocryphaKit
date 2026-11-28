from __future__ import annotations
import argparse
import hashlib
import json
import os
import shutil
import struct
import sys
import time
from dataclasses import dataclass,field
from pathlib import Path
PKC_MAGIC=b"GDPC"
PCK_V3=3
PCK_V4=4
PACK_DIR_ENCRYPTED=1 << 0
PACK_REL_FILEBASE=1 << 1
PACK_SPARSE_BUNDLE=1 << 2
PACK_FILE_ENCRYPTED=1 << 0
FILE_ALIGNMENT=0x200
PACK_BASE=0x1000
AUTOLOAD_NAME="ApocryphaKit"
AUTOLOAD_PATH="*res://apocrypha/boot.gd"
KIT_PREFIX="apocrypha/"
KIT_ROOT=Path(__file__).resolve().parents[1]
DEFAULT_GAME_DIR=KIT_ROOT.parent
BACKUP_SUFFIX=".original.exe"
TEMP_SUFFIX=".apocrypha-new"
class ApocryphaError(Exception):
  pass
def align(value: int,alignment: int) -> int:
  return (value + alignment - 1) // alignment * alignment
@dataclass
class Section:
  index: int
  name: str
  header_offset: int
  virtual_size: int
  virtual_address: int
  raw_size: int
  raw_offset: int
def pe_sections(data: bytes) -> list[Section]:
  if data[:2] != b"MZ":
    raise ApocryphaError("not a PE executable (missing MZ header)")
  pe=struct.unpack_from("<I",data,0x3C)[0]
  if data[pe : pe + 4] != b"PE\0\0":
    raise ApocryphaError("not a PE executable (missing PE signature)")
  count=struct.unpack_from("<H",data,pe + 6)[0]
  opt_size=struct.unpack_from("<H",data,pe + 20)[0]
  table=pe + 24 + opt_size
  sections=[]
  for i in range(count):
    hdr=table + 40 * i
    name=data[hdr : hdr + 8].rstrip(b"\0").decode("ascii","replace")
    vsize,vaddr,raw_size,raw_offset=struct.unpack_from("<IIII",data,hdr + 8)
    sections.append(Section(i,name,hdr,vsize,vaddr,raw_size,raw_offset))
  return sections
def find_pck_section(data: bytes) -> Section:
  for section in pe_sections(data):
    if section.name=="pck":
      return section
  raise ApocryphaError('no PE section named "pck" in the executable')
def probe_executable(path: Path) -> bool:
  try:
    with open(path,"rb") as handle:
      head=handle.read(8192)
      if head[:2] != b"MZ":
        return False
      pe=struct.unpack_from("<I",head,0x3C)[0]
      if pe + 24 > len(head):
        return False
      count=struct.unpack_from("<H",head,pe + 6)[0]
      opt_size=struct.unpack_from("<H",head,pe + 20)[0]
      table=pe + 24 + opt_size
      for i in range(count):
        hdr=table + 40 * i
        if hdr + 24 > len(head):
          return False
        if head[hdr : hdr + 8].rstrip(b"\0") != b"pck":
          continue
        raw_offset=struct.unpack_from("<I",head,hdr + 20)[0]
        handle.seek(raw_offset)
        return handle.read(4)==PKC_MAGIC
  except (OSError,struct.error):
    return False
  return False
def find_game_exe(game_dir: Path) -> Path:
  preferred=game_dir / "IRON_EDEN.exe"
  if preferred.is_file() and probe_executable(preferred):
    return preferred
  for candidate in sorted(game_dir.glob("*.exe")):
    if candidate.name.lower().endswith(BACKUP_SUFFIX) or candidate==preferred:
      continue
    if probe_executable(candidate):
      return candidate
  raise ApocryphaError(
    f"no Godot game executable found in {game_dir}\n"
    "    Put the ApocryphaKit folder next to IRON_EDEN.exe."
  )
def backup_path(exe: Path) -> Path:
  return exe.with_name(exe.stem + BACKUP_SUFFIX)
@dataclass
class PackEntry:
  path: str
  offset: int
  size: int
  md5: bytes
  flags: int
@dataclass
class Pck:
  version: int
  engine: tuple[int,int,int]
  flags: int
  start: int
  section: Section
  entries: list[PackEntry]=field(default_factory=list)
def read_pck(data: bytes) -> Pck:
  section=find_pck_section(data)
  start=section.raw_offset
  if data[start : start + 4] != PKC_MAGIC:
    raise ApocryphaError("embedded PCK magic not found at the pck section start")
  version,vmaj,vmin,vpatch,flags=struct.unpack_from("<IIIII",data,start + 4)
  if version not in (PCK_V3,PCK_V4):
    raise ApocryphaError(f"unsupported PCK version {version} (support: v3, v4)")
  if flags & PACK_SPARSE_BUNDLE:
    raise ApocryphaError("sparse-bundle PCKs are not supported")
  if flags & PACK_DIR_ENCRYPTED:
    raise ApocryphaError("encrypted PCK directories are not supported")
  file_base=struct.unpack_from("<Q",data,start + 24)[0] + start
  dir_offset=struct.unpack_from("<Q",data,start + 32)[0] + start
  count=struct.unpack_from("<I",data,dir_offset)[0]
  pos=dir_offset + 4
  entries=[]
  for _ in range(count):
    name_len=struct.unpack_from("<I",data,pos)[0]
    pos += 4
    path=data[pos : pos + name_len].rstrip(b"\0").decode("utf-8")
    pos += name_len
    offset,size=struct.unpack_from("<QQ",data,pos)
    pos += 16
    md5=data[pos : pos + 16]
    pos += 16
    entry_flags=struct.unpack_from("<I",data,pos)[0]
    pos += 4
    entries.append(PackEntry(path,file_base + offset,size,md5,entry_flags))
  return Pck(version,(vmaj,vmin,vpatch),flags,start,section,entries)
def build_pck(version: int,engine: tuple[int,int,int],entries: list[tuple[str,bytes,int]]) -> bytes:
  out=bytearray()
  out += PKC_MAGIC
  out += struct.pack("<IIIII",version,engine[0],engine[1],engine[2],PACK_REL_FILEBASE)
  out += struct.pack("<QQ",PACK_BASE,0)
  if len(out) > PACK_BASE:
    raise ApocryphaError("pack header larger than PACK_BASE")
  out += b"\0" * (PACK_BASE - len(out))
  directory: list[tuple[str,int,int,bytes,int]]=[]
  for path,payload,flags in sorted(entries,key=lambda e: e[0]):
    offset=len(out) - PACK_BASE
    out += payload
    directory.append((path,offset,len(payload),hashlib.md5(payload).digest(),flags))
  dir_offset=len(out)
  out += struct.pack("<I",len(directory))
  for path,offset,size,md5,flags in directory:
    name=path.encode("utf-8")
    out += struct.pack("<I",len(name))
    out += name
    out += struct.pack("<QQ",offset,size)
    out += md5
    out += struct.pack("<I",flags)
  struct.pack_into("<Q",out,32,dir_offset)
  return bytes(out)
def patch_exe(original: bytes,pack: bytes) -> bytes:
  section=find_pck_section(original)
  if section.raw_offset + section.raw_size != len(original):
    raise ApocryphaError(
      "the pck section is not the last section in this executable; refusing to relocate"
    )
  head=bytearray(original[: section.raw_offset])
  body=pack + b"\0" * (align(len(pack),FILE_ALIGNMENT) - len(pack))
  struct.pack_into("<I",head,section.header_offset + 16,len(body))
  return bytes(head) + body
def parse_project_binary(raw: bytes) -> list[tuple[str,bytes]]:
  if raw[:4] != b"ECFG":
    raise ApocryphaError("project.binary does not start with the ECFG header")
  count=struct.unpack_from("<I",raw,4)[0]
  pos=8
  items: list[tuple[str,bytes]]=[]
  for _ in range(count):
    name_len=struct.unpack_from("<I",raw,pos)[0]
    pos += 4
    key=raw[pos : pos + name_len].decode("utf-8")
    pos += name_len
    value_len=struct.unpack_from("<I",raw,pos)[0]
    pos += 4
    value=raw[pos : pos + value_len]
    pos += value_len
    items.append((key,value))
  if pos != len(raw):
    raise ApocryphaError(f"trailing bytes in project.binary ({len(raw) - pos})")
  return items
def encode_string_variant(value: str) -> bytes:
  raw=value.encode("utf-8")
  out=struct.pack("<II",4,len(raw)) + raw
  return out + b"\0" * (align(len(out),4) - len(out))
def patch_project_binary(raw: bytes,name: str,path: str) -> tuple[bytes,bool]:
  items=parse_project_binary(raw)
  key=f"autoload/{name}"
  value=encode_string_variant(path)
  replaced=False
  for i,(existing,_) in enumerate(items):
    if existing==key:
      items[i]=(key,value)
      replaced=True
      break
  if not replaced:
    items.append((key,value))
  out=bytearray(b"ECFG")
  out += struct.pack("<I",len(items))
  for k,v in items:
    key_bytes=k.encode("utf-8")
    out += struct.pack("<I",len(key_bytes)) + key_bytes
    out += struct.pack("<I",len(v)) + v
  return bytes(out),replaced
def collect_kit_scripts() -> dict[str,bytes]:
  root=KIT_ROOT / "apocrypha"
  if not root.is_dir():
    raise ApocryphaError(f"runtime scripts missing: {root}")
  scripts: dict[str,bytes]={}
  for path in sorted(root.rglob("*")):
    if path.is_file():
      scripts[f"{KIT_PREFIX}{path.relative_to(root).as_posix()}"]=path.read_bytes()
  if "apocrypha/boot.gd" not in scripts:
    raise ApocryphaError("apocrypha/boot.gd is missing; the kit folder is incomplete")
  return scripts
def is_patched(pck: Pck) -> bool:
  return any(entry.path.startswith(KIT_PREFIX) for entry in pck.entries)
def build_payload(source: Path) -> tuple[bytes,dict]:
  original=source.read_bytes()
  pck=read_pck(original)
  payload: dict[str,tuple[bytes,int]]={}
  dropped=0
  for entry in pck.entries:
    if entry.path.startswith(KIT_PREFIX):
      dropped += 1
      continue
    if entry.flags & PACK_FILE_ENCRYPTED:
      raise ApocryphaError(f"encrypted pack entry: {entry.path}")
    payload[entry.path]=(original[entry.offset : entry.offset + entry.size],entry.flags)
  if "project.binary" not in payload:
    raise ApocryphaError("project.binary not found in the pack")
  patched_project,replaced=patch_project_binary(
    payload["project.binary"][0],AUTOLOAD_NAME,AUTOLOAD_PATH
  )
  payload["project.binary"]=(patched_project,payload["project.binary"][1])
  scripts=collect_kit_scripts()
  for path,data in scripts.items():
    payload[path]=(data,0)
  entries=[(path,data,flags) for path,(data,flags) in payload.items()]
  pack=build_pck(pck.version,pck.engine,entries)
  info={
    "engine": ".".join(map(str,pck.engine)),
    "pck_version": pck.version,
    "original_entries": len(pck.entries),
    "stale_kit_entries_dropped": dropped,
    "kit_scripts": len(scripts),
    "total_entries": len(entries),
    "autoload_replaced": replaced,
    "pack_bytes": len(pack),
  }
  return patch_exe(original,pack),info
def verify_install(exe: Path) -> bool:
  data=exe.read_bytes()
  pck=read_pck(data)
  paths={entry.path for entry in pck.entries}
  problems=[]
  for required in ("project.binary","apocrypha/boot.gd","apocrypha/kit.gd",
          "apocrypha/mod_menu.gd","apocrypha/menu_injector.gd",
          "apocrypha/mod_info.gd","apocrypha/api.gd"):
    if required not in paths:
      problems.append(f"missing res://{required}")
  project=next((e for e in pck.entries if e.path=="project.binary"),None)
  autoload_ok=False
  if project is not None:
    items=parse_project_binary(data[project.offset : project.offset + project.size])
    autoload_ok=any(
      key==f"autoload/{AUTOLOAD_NAME}" and value.endswith(encode_string_variant(AUTOLOAD_PATH))
      for key,value in items
    )
    if not autoload_ok:
      problems.append("autoload entry missing from project.binary")
    if len(items) < 100:
      problems.append(f"project.binary looks truncated ({len(items)} settings)")
  for problem in problems:
    print(f"[!] {problem}")
  return not problems
def install(game_dir: Path) -> int:
  started=time.time()
  game_dir=game_dir.resolve()
  print(f"[1/4] game folder : {game_dir}")
  exe=find_game_exe(game_dir)
  print(f"      executable  : {exe.name}")
  if not (game_dir / "ApocryphaKit").is_dir():
    print("[!] warning: ApocryphaKit folder not found in the game folder")
  backup=backup_path(exe)
  data=exe.read_bytes()
  pck=read_pck(data)
  if is_patched(pck):
    if not backup.is_file():
      raise ApocryphaError(
        "the game is already patched but the pristine backup is missing.\n"
        "    Restore IRON_EDEN.exe via Steam (Verify integrity of game files), then run install again."
      )
    source=backup
    print(f"[2/4] source       : {backup.name} (already installed, rebuilding from backup)")
  else:
    source=exe
    if not backup.is_file() or backup.stat().st_size != exe.stat().st_size:
      print(f"[2/4] backup       : {backup.name}")
      shutil.copy2(exe,backup)
    else:
      print(f"[2/4] backup       : {backup.name} (kept)")
  print(f"[3/4] building     : {'/'.join(map(str, pck.engine))} pack, patching autoload")
  patched,info=build_payload(source)
  print(f"      entries      : {info['total_entries']} "
    f"({info['kit_scripts']} kit scripts, {info['stale_kit_entries_dropped']} stale dropped)")
  print(f"      pack         : {info['pack_bytes']:,} bytes")
  tmp=exe.with_name(exe.name + TEMP_SUFFIX)
  print(f"[4/4] writing      : {exe.name} ({len(patched):,} bytes)")
  try:
    tmp.write_bytes(patched)
    os.replace(tmp,exe)
  except OSError as exc:
    tmp.unlink(missing_ok=True)
    raise ApocryphaError(f"could not replace {exe.name}: {exc}\n    Close the game and try again.") from exc
  if not verify_install(exe):
    shutil.copy2(backup,exe)
    raise ApocryphaError("patched executable failed verification; original exe restored")
  (KIT_ROOT / "install-info.json").write_text(json.dumps({
    "installed_at": time.strftime("%Y-%m-%dT%H:%M:%S"),
    "game_dir": str(game_dir),
    "executable": exe.name,
    "backup": backup.name,
    "engine": info["engine"],
    "entries": info["total_entries"],
    "seconds": round(time.time() - started,2),
  },indent=2))
  print(f"\n[+] ApocryphaKit installed in {round(time.time() - started, 2)}s")
  print("[+] Launch IRON EDEN and open MODS between SETTINGS and CRASH LOGS.")
  print("[+] Run uninstall.bat to restore the original executable.")
  return 0
def uninstall(game_dir: Path) -> int:
  game_dir=game_dir.resolve()
  exe=find_game_exe(game_dir)
  backup=backup_path(exe)
  if not backup.is_file():
    data=exe.read_bytes()
    if is_patched(read_pck(data)):
      raise ApocryphaError(
        "the game is patched but the original backup is missing.\n"
        "    Use Steam -> Verify integrity of game files to restore IRON_EDEN.exe."
      )
    print("[+] nothing to do: this executable is not patched")
    return 0
  data=exe.read_bytes()
  patched=is_patched(read_pck(data))
  if not patched:
    print("[+] executable is already clean; removing leftover backup")
    backup.unlink()
    return 0
  print(f"[1/2] restoring    : {backup.name} -> {exe.name}")
  tmp=exe.with_name(exe.name + TEMP_SUFFIX)
  try:
    shutil.copy2(backup,tmp)
    os.replace(tmp,exe)
  except OSError as exc:
    tmp.unlink(missing_ok=True)
    raise ApocryphaError(f"could not restore {exe.name}: {exc}\n    Close the game and try again.") from exc
  backup.unlink()
  info=KIT_ROOT / "install-info.json"
  info.unlink(missing_ok=True)
  print("[2/2] done        : original executable restored")
  print("[+] Mods/ was left untouched. Delete it yourself if you want the mods gone.")
  return 0
def show_info(game_dir: Path) -> int:
  exe=find_game_exe(game_dir)
  data=exe.read_bytes()
  pck=read_pck(data)
  print(f"game folder : {game_dir.resolve()}")
  print(f"executable  : {exe.name} ({len(data):,} bytes)")
  print(f"pck section : {pck.start:,} ({pck.section.raw_size:,} bytes)")
  print(f"pack        : v{pck.version}, engine {'.'.join(map(str, pck.engine))}")
  print(f"entries     : {len(pck.entries)}")
  print(f"installed   : {'yes' if is_patched(pck) else 'no'}")
  for entry in pck.entries:
    if entry.path=="project.binary":
      items=parse_project_binary(data[entry.offset : entry.offset + entry.size])
      autoloads=[key for key,_ in items if key.startswith("autoload/")]
      print(f"settings    : {len(items)} keys, {len(autoloads)} autoloads")
      print(f"kit autoload: {'present' if f'autoload/{AUTOLOAD_NAME}' in autoloads else 'absent'}")
  backup=backup_path(exe)
  print(f"backup      : {backup.name if backup.is_file() else '(none)'}")
  mods=game_dir / "Mods"
  installed_mods=sorted(p.name for p in mods.iterdir() if p.is_dir()) if mods.is_dir() else []
  print(f"mods        : {', '.join(installed_mods) if installed_mods else '(none)'}")
  return 0
def main(argv: list[str]) -> int:
  parser=argparse.ArgumentParser(
    prog="apocrypha",description="ApocryphaKit installer for IRON EDEN"
  )
  parser.add_argument("--game",type=Path,default=DEFAULT_GAME_DIR,
            help="IRON EDEN folder (default: the folder containing ApocryphaKit)")
  sub=parser.add_subparsers(dest="cmd",required=True)
  commands=[
    sub.add_parser("install",help="patch the game executable in place"),
    sub.add_parser("uninstall",help="restore the original executable"),
    sub.add_parser("info",help="show pack information"),
    sub.add_parser("verify",help="verify the installed executable"),
  ]
  for command in commands:
    command.add_argument("--game",type=Path,default=argparse.SUPPRESS,metavar="DIR",
              help="IRON EDEN folder (default: the folder containing ApocryphaKit)")
  args=parser.parse_args(argv)
  try:
    if args.cmd=="install":
      return install(args.game)
    if args.cmd=="uninstall":
      return uninstall(args.game)
    if args.cmd=="info":
      return show_info(args.game)
    if args.cmd=="verify":
      exe=find_game_exe(args.game.resolve())
      data=exe.read_bytes()
      pck=read_pck(data)
      print(f"[i] {exe.name}: {len(pck.entries)} entries, PCK v{pck.version}, "
        f"engine {'.'.join(map(str, pck.engine))}, installed={'yes' if is_patched(pck) else 'no'}")
      return 0 if verify_install(exe) and is_patched(pck) else 1
  except ApocryphaError as exc:
    print(f"[!] {exc}")
    return 1
  return 0
if __name__=="__main__":
  sys.exit(main(sys.argv[1:]))
