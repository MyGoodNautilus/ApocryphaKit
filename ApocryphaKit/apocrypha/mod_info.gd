extends RefCounted
var id:=""
var dir_path:=""
var manifest: Dictionary={}
var name:=""
var author:="Unknown"
var description:=""
var version:="0.0.0"
var main_rel:="main.gd"
var asset_folder:="assets"
var thumbnail_rel:="thumbnail.png"
var depends: Array=[]
var enabled_by_default:=true
var enabled:=true
var errors: Array=[]
var warnings: Array=[]
var files: PackedStringArray=[]
var hash:=""
var zip_path:=""
var mounted:=false
var mod_script: Script=null
var instance: Object=null
var api: RefCounted=null
var loaded:=false
var load_error:=""
var _mtime_signature:=-1
func apply_manifest(dir_name: String,folder: String,data: Dictionary) -> void:
  dir_path=folder
  manifest=data
  id=_clean_id(data.get("id",dir_name),dir_name)
  name=str(data.get("name",dir_name)).strip_edges()
  if name.is_empty():
    name=dir_name
  author=str(data.get("author","Unknown")).strip_edges()
  description=str(data.get("description","")).strip_edges()
  version=str(data.get("version","0.0.0")).strip_edges()
  if version.is_empty():
    version="0.0.0"
  main_rel=_clean_rel(data.get("main","main.gd"),"main.gd")
  asset_folder=_clean_rel(data.get("asset_folder","assets"),"assets")
  thumbnail_rel=_clean_rel(data.get("thumbnail","thumbnail.png"),"thumbnail.png")
  enabled_by_default=bool(data.get("enabled_by_default",true))
  var raw_depends=data.get("depends",[])
  if raw_depends is Array:
    for entry in raw_depends:
      if entry is String:
        depends.append({ "id": _clean_id(entry,entry),"version": "" })
      elif entry is Dictionary:
        var dep_id:=_clean_id(entry.get("id",""),"")
        if not dep_id.is_empty():
          depends.append({ "id": dep_id,"version": str(entry.get("version","")).strip_edges() })
static func _clean_id(value: Variant,fallback: String) -> String:
  var text:=str(value).strip_edges()
  var out:=""
  for i in text.length():
    var c:=text[i]
    if c.is_valid_identifier() or (c >= "0" and c <= "9") or c=="_" or c=="-":
      out += c
  if out.is_empty():
    out=fallback
  return out
static func _clean_rel(value: Variant,fallback: String) -> String:
  var text:=str(value).strip_edges().replace("\\","/")
  while text.begins_with("./"):
    text=text.substr(2)
  while text.begins_with("/"):
    text=text.substr(1)
  if text.is_empty() or text.contains("..") or text.contains(":"):
    return fallback
  return text
static func parse_version(text: String) -> Array:
  var clean:=text.strip_edges().lstrip("vV")
  var core:=clean.split("-",true,1)[0].split("+",true,1)[0]
  var parts:=core.split(".",true)
  var out: Array=[0,0,0]
  for i in min(3,parts.size()):
    var part:=parts[i]
    var digits:=""
    for c in part:
      if c >= "0" and c <= "9":
        digits += c
      else:
        break
    out[i]=int(digits) if not digits.is_empty() else 0
  return out
static func compare_versions(a: String,b: String) -> int:
  var va:=parse_version(a)
  var vb:=parse_version(b)
  for i in 3:
    if int(va[i]) != int(vb[i]):
      return -1 if int(va[i]) < int(vb[i]) else 1
  return 0
static func version_satisfies(have: String,requirement: String) -> bool:
  var req:=requirement.strip_edges()
  if req.is_empty():
    return true
  var op:="="
  for candidate in [">=","<=","==",">","<","=","^","~"]:
    if req.begins_with(candidate):
      op=candidate
      req=req.substr(candidate.length()).strip_edges()
      break
  var cmp:=compare_versions(have,req)
  var have_parts:=parse_version(have)
  var req_parts:=parse_version(req)
  match op:
    ">=":
      return cmp >= 0
    ">":
      return cmp > 0
    "<=":
      return cmp <= 0
    "<":
      return cmp < 0
    "^":
      return int(have_parts[0])==int(req_parts[0]) and cmp >= 0
    "~":
      return int(have_parts[0])==int(req_parts[0]) and int(have_parts[1])==int(req_parts[1]) and cmp >= 0
    _:
      return cmp==0
func status_text() -> String:
  if not errors.is_empty():
    return "Unavailable: " + str(errors[0])
  if not load_error.is_empty():
    return "Error: " + load_error
  if not enabled:
    return "Disabled"
  if loaded:
    return "Loaded"
  return "Not loaded"
func status_color() -> Color:
  if not errors.is_empty():
    return Color("#e0705d")
  if not load_error.is_empty():
    return Color("#e0705d")
  if not enabled:
    return Color("#7d8b93")
  if loaded:
    return Color("#77c98a")
  return Color("#d8a657")
func all_diagnostics() -> String:
  var lines: Array=[]
  for error in errors:
    lines.append(str(error))
  if not load_error.is_empty():
    lines.append(str(load_error))
  for warning in warnings:
    lines.append(str(warning))
  return "\n".join(lines)
