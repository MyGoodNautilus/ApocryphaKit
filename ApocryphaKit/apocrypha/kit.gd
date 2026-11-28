extends Node
const ModInfo:=preload("res://apocrypha/mod_info.gd")
const MenuInjector:=preload("res://apocrypha/menu_injector.gd")
const ModMenu:=preload("res://apocrypha/mod_menu.gd")
const ModAPI:=preload("res://apocrypha/api.gd")
const KIT_VERSION:="0.1.0"
const CACHE_ROOT:="user://apocrypha"
const CACHE_DIR:="user://apocrypha/cache"
const STATE_PATH:="user://apocrypha/state.json"
const STAGED_ROOT:="apocrypha_mods"
const LIVE_RELOAD_INTERVAL:=1.0
signal mods_changed
var game_dir:=""
var mods_dir:=""
var mods: Array=[]
var by_id: Dictionary={}
var load_order: Array=[]
var live_reload:=true
var _host: Node
var _hud: CanvasLayer
var _menu_layer: CanvasLayer
var _menu: Control
var _menu_button_ref: WeakRef=null
var _inject_timer:=0.0
var _watch_timer:=0.0
var _state: Dictionary={}
var _signatures: Dictionary={}
var _thumbs: Dictionary={}
var _shutting_down:=false
var _process_enabled:=false
func setup() -> void:
  game_dir=OS.get_executable_path().get_base_dir()
  if OS.has_feature("editor"):
    game_dir=ProjectSettings.globalize_path("res://").trim_suffix("/")
  mods_dir=game_dir.path_join("Mods")
  DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CACHE_ROOT))
  DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CACHE_DIR))
  _host=Node.new()
  _host.name="ModHost"
  add_child(_host)
  _hud=CanvasLayer.new()
  _hud.name="ModHud"
  _hud.layer=90
  add_child(_hud)
  _load_state()
  scan()
  resolve()
  _load_enabled()
  _prune_cache()
  _process_enabled=true
  set_process(true)
  _log("ApocryphaKit %s ready - %d mod(s), %d loaded" % [KIT_VERSION,mods.size(),loaded_count()])
func scan() -> void:
  mods.clear()
  by_id.clear()
  if not DirAccess.dir_exists_absolute(mods_dir):
    DirAccess.make_dir_recursive_absolute(mods_dir)
  var folders:=DirAccess.get_directories_at(mods_dir)
  _log("Scanning %s (%d folder(s))" % [mods_dir,folders.size()])
  for entry in folders:
    if entry.begins_with("."):
      continue
    var info=_read_mod(mods_dir.path_join(entry),entry)
    if info != null:
      mods.append(info)
      by_id[info.id]=info
  mods.sort_custom(func(a,b): return a.name.naturalnocasecmp_to(b.name) < 0)
func _read_mod(folder: String,dir_name: String) -> RefCounted:
  var manifest_path:=folder.path_join("mod.json")
  if not FileAccess.file_exists(manifest_path):
    manifest_path=folder.path_join("mods.json")
  if not FileAccess.file_exists(manifest_path):
    _log("Skipping '%s': no mod.json" % dir_name)
    return null
  var text:=FileAccess.get_file_as_string(manifest_path)
  var parser:=JSON.new()
  var error:=parser.parse(text)
  if error != OK:
    var broken=ModInfo.new()
    broken.apply_manifest(dir_name,folder,{})
    broken.errors.append("mod.json line %d: %s" % [parser.get_error_line(),parser.get_error_message()])
    return broken
  if not (parser.data is Dictionary):
    var broken=ModInfo.new()
    broken.apply_manifest(dir_name,folder,{})
    broken.errors.append("mod.json must contain a JSON object")
    return broken
  var info=ModInfo.new()
  info.apply_manifest(dir_name,folder,parser.data)
  if info.id != dir_name:
    info.warnings.append("Folder name '%s' differs from manifest id '%s'" % [dir_name,info.id])
  if info.main_rel.ends_with(".cs"):
    info.errors.append("C# mods require the .NET build of Godot; IRON EDEN ships the standard build, so main.cs cannot run.")
  elif not FileAccess.file_exists(folder.path_join(info.main_rel)):
    info.errors.append("Entry script not found: %s" % info.main_rel)
  if info.main_rel.ends_with(".gd"):
    pass
  elif not info.main_rel.ends_with(".cs"):
    info.errors.append("Unsupported entry script type: %s" % info.main_rel)
  return info
func resolve() -> void:
  load_order.clear()
  var visiting: Dictionary={}
  var done: Dictionary={}
  for info in mods:
    _visit(info,visiting,done)
func _visit(info,visiting: Dictionary,done: Dictionary) -> void:
  if done.has(info.id):
    return
  if visiting.has(info.id):
    if not info.errors.has("Dependency cycle detected"):
      info.errors.append("Dependency cycle detected")
    return
  visiting[info.id]=true
  for dep in info.depends:
    var dep_id:=str(dep.get("id",""))
    var target=by_id.get(dep_id)
    if target==null:
      info.errors.append("Missing dependency: %s" % dep_id)
      continue
    var requirement:=str(dep.get("version",""))
    if not requirement.is_empty() and not ModInfo.version_satisfies(target.version,requirement):
      info.errors.append("Needs %s %s (installed: %s)" % [dep_id,requirement,target.version])
      continue
    _visit(target,visiting,done)
  visiting.erase(info.id)
  done[info.id]=true
  load_order.append(info.id)
func _load_enabled() -> void:
  for info in mods:
    info.enabled=enabled_for(info)
  for id in load_order:
    var info=by_id.get(id)
    if info==null or not info.enabled or not info.errors.is_empty():
      continue
    var blocked:=_missing_dependency(info)
    if not blocked.is_empty():
      info.load_error=blocked
      continue
    _start(info)
func _missing_dependency(info) -> String:
  for dep in info.depends:
    var dep_id:=str(dep.get("id",""))
    var target=by_id.get(dep_id)
    if target==null:
      return "Missing dependency: %s" % dep_id
    if not target.loaded:
      return "Requires '%s', which is not loaded" % dep_id
  return ""
func _start(info) -> bool:
  info.load_error=""
  if not _mount(info):
    return false
  var res_path:=mod_res_root(info.id).path_join(info.main_rel)
  var script=ResourceLoader.load(res_path,"",ResourceLoader.CACHE_MODE_IGNORE)
  if script==null or not (script is Script):
    info.load_error="Failed to compile %s (see the engine log)" % info.main_rel
    return false
  if not (script as Script).can_instantiate():
    info.load_error="%s cannot be instantiated - extend Node or RefCounted" % info.main_rel
    return false
  var object: Object=(script as Script).new()
  if object==null:
    info.load_error="Failed to instantiate %s" % info.main_rel
    return false
  info.mod_script=script
  info.instance=object
  info.api=ModAPI.new(self,info)
  if object is Node:
    (object as Node).name=info.id
    _host.add_child(object)
  if object.has_method("apocrypha_ready"):
    object.call("apocrypha_ready",info.api)
  info.loaded=true
  info.mounted=true
  _signatures[info.id]=_signature(info.dir_path)
  return true
func _mount(info) -> bool:
  info.files=_walk(info.dir_path)
  info.hash=_hash_files(info.dir_path,info.files)
  var zip_name:="apocrypha_%s_%s.zip" % [info.id,info.hash.substr(0,12)]
  var zip_abs:=ProjectSettings.globalize_path(CACHE_DIR).path_join(zip_name)
  if not FileAccess.file_exists(zip_abs):
    var error:=_write_zip(info,zip_abs)
    if error != OK:
      info.load_error="Could not write cached pack (%s)" % error_string(error)
      return false
  if not ProjectSettings.load_resource_pack(zip_abs,true):
    info.load_error="Could not mount cached pack %s" % zip_name
    return false
  info.zip_path=zip_abs
  info.mounted=true
  return true
func _write_zip(info,zip_abs: String) -> Error:
  DirAccess.remove_absolute(zip_abs)
  var packer:=ZIPPacker.new()
  var error:=packer.open(zip_abs)
  if error != OK:
    return error
  for rel in info.files:
    var bytes:=FileAccess.get_file_as_bytes(info.dir_path.path_join(rel))
    if bytes==null:
      continue
    packer.start_file("%s/%s/%s" % [STAGED_ROOT,info.id,rel])
    packer.write_file(bytes)
    packer.close_file()
  packer.close()
  return OK
func _stop(info) -> void:
  if info.instance != null:
    if info.instance.has_method("apocrypha_shutdown"):
      info.instance.call("apocrypha_shutdown")
    if info.instance is Node:
      var node:=info.instance as Node
      if node.get_parent() != null:
        node.get_parent().remove_child(node)
      node.queue_free()
  info.instance=null
  info.mod_script=null
  info.api=null
  info.loaded=false
func enable(id: String) -> bool:
  var info=by_id.get(id)
  if info==null:
    return false
  if not info.errors.is_empty():
    return false
  for dep in info.depends:
    var target=by_id.get(str(dep.get("id","")))
    if target==null:
      info.load_error="Missing dependency: %s" % str(dep.get("id",""))
      return false
    if not target.loaded and not enable(target.id):
      info.load_error="Requires '%s', which could not be enabled" % target.id
      return false
  info.enabled=true
  _set_state(id,true)
  var ok:=_start(info)
  mods_changed.emit()
  return ok
func disable(id: String) -> void:
  var info=by_id.get(id)
  if info==null:
    return
  info.enabled=false
  info.load_error=""
  _set_state(id,false)
  _stop(info)
  mods_changed.emit()
func reload_mod(id: String) -> bool:
  var info=by_id.get(id)
  if info==null or not info.enabled:
    return false
  _stop(info)
  var ok:=_start(info)
  mods_changed.emit()
  return ok
func reload_all() -> void:
  for id in load_order:
    var info=by_id.get(id)
    if info != null and info.enabled and info.errors.is_empty():
      _stop(info)
      _start(info)
  mods_changed.emit()
func loaded_count() -> int:
  var count:=0
  for info in mods:
    if info.loaded:
      count += 1
  return count
func mod_res_root(id: String) -> String:
  return "res://%s/%s" % [STAGED_ROOT,id]
func get_mod_instance(id: String):
  var info=by_id.get(id)
  if info==null or not info.loaded:
    return null
  return info.instance
func get_mod_script(id: String,relative_path: String) -> Script:
  var info=by_id.get(id)
  if info==null or not info.mounted:
    return null
  var path:=mod_res_root(id).path_join(relative_path)
  if not ResourceLoader.exists(path):
    return null
  var resource=ResourceLoader.load(path,"",ResourceLoader.CACHE_MODE_REUSE)
  return resource if resource is Script else null
func load_mod_texture(id: String,relative_path: String) -> Texture2D:
  var info=by_id.get(id)
  if info==null:
    return null
  if info.mounted:
    var texture:=_load_texture_file(mod_res_root(id).path_join(relative_path))
    if texture != null:
      return texture
  return _load_texture_file(info.dir_path.path_join(relative_path))
func _load_texture_file(path: String) -> Texture2D:
  if not FileAccess.file_exists(path):
    return null
  var bytes:=FileAccess.get_file_as_bytes(path)
  if bytes==null or bytes.is_empty():
    return null
  var image:=Image.new()
  var error:=image.load_png_from_buffer(bytes)
  if error != OK:
    error=image.load_webp_from_buffer(bytes)
  if error != OK:
    error=image.load_jpg_from_buffer(bytes)
  if error != OK:
    return null
  return ImageTexture.create_from_image(image)
func thumbnail_for(info) -> Texture2D:
  if _thumbs.has(info.id):
    return _thumbs[info.id]
  var texture:=_load_texture_file(info.dir_path.path_join(info.thumbnail_rel))
  if texture==null and info.mounted:
    texture=_load_texture_file(mod_res_root(info.id).path_join(info.thumbnail_rel))
  _thumbs[info.id]=texture
  return texture
func hud_layer() -> CanvasLayer:
  return _hud
func broadcast_event(source_id: String,event_name: String,payload=null) -> void:
  for info in mods:
    if not info.loaded or info.instance==null:
      continue
    if info.instance.has_method("apocrypha_event"):
      info.instance.call("apocrypha_event",event_name,payload)
func open_menu() -> void:
  _ensure_menu()
  if _menu != null:
    _menu.call("open")
func close_menu() -> void:
  if _menu != null:
    _menu.call("close")
func _apply_menu_font() -> void:
  var live=_menu_button_ref.get_ref() if _menu_button_ref != null else null
  if _menu != null and live != null and is_instance_valid(live):
    _menu.call("use_game_font",live)
func _ensure_menu() -> void:
  if _menu_layer==null:
    _menu_layer=CanvasLayer.new()
    _menu_layer.name="ApocryphaMenuLayer"
    _menu_layer.layer=128
    add_child(_menu_layer)
  if _menu==null:
    _menu=ModMenu.new()
    _menu.name="ApocryphaModMenu"
    _menu.call("bind",self)
    _menu_layer.add_child(_menu)
  _apply_menu_font()
func _ensure_menu_button() -> void:
  var current=_menu_button_ref.get_ref() if _menu_button_ref != null else null
  if current != null and is_instance_valid(current) and (current as Node).is_inside_tree():
    return
  var root: Node=get_tree().current_scene
  if root==null:
    root=get_tree().root
  var button:=MenuInjector.install(root,Callable(self,"open_menu"))
  if button != null:
    _menu_button_ref=weakref(button)
    _apply_menu_font()
    _log("MODS button injected between SETTINGS and CRASH LOGS")
func _process(delta: float) -> void:
  if not _process_enabled or _shutting_down:
    return
  _inject_timer += delta
  if _inject_timer >= 0.5:
    _inject_timer=0.0
    _ensure_menu_button()
  if live_reload:
    _watch_timer += delta
    if _watch_timer >= LIVE_RELOAD_INTERVAL:
      _watch_timer=0.0
      _poll_changes()
func _poll_changes() -> void:
  for info in mods:
    if not info.loaded:
      continue
    var signature:=_signature(info.dir_path)
    if _signatures.has(info.id) and _signatures[info.id] != signature:
      _log("Change detected in '%s' - recompiling" % info.id)
      _thumbs.erase(info.id)
      reload_mod(info.id)
func _signature(path: String) -> String:
  var files:=_walk(path)
  var newest:=0
  for rel in files:
    newest=max(newest,int(FileAccess.get_modified_time(path.path_join(rel))))
  return "%d:%d" % [files.size(),newest]
func _walk(root: String,sub:="") -> PackedStringArray:
  var out: PackedStringArray=[]
  var folder:=root if sub.is_empty() else root.path_join(sub)
  for name in DirAccess.get_files_at(folder):
    if not name.begins_with("."):
      out.append(name if sub.is_empty() else sub.path_join(name))
  for name in DirAccess.get_directories_at(folder):
    if not name.begins_with("."):
      out.append_array(_walk(root,name if sub.is_empty() else sub.path_join(name)))
  out.sort()
  return out
func _hash_files(root: String,files: PackedStringArray) -> String:
  var context:=HashingContext.new()
  context.start(HashingContext.HASH_SHA256)
  for rel in files:
    context.update(rel.to_utf8_buffer())
    var bytes:=FileAccess.get_file_as_bytes(root.path_join(rel))
    if bytes != null:
      context.update(bytes)
  return context.finish().hex_encode()
func _prune_cache() -> void:
  var keep: Dictionary={}
  for info in mods:
    if not info.zip_path.is_empty():
      keep[(info.zip_path as String).get_file()]=true
  var folder:=ProjectSettings.globalize_path(CACHE_DIR)
  for name in DirAccess.get_files_at(folder):
    if name.ends_with(".zip") and not keep.has(name):
      DirAccess.remove_absolute(folder.path_join(name))
func enabled_for(info) -> bool:
  var saved=_state.get("enabled",{})
  if saved is Dictionary and saved.has(info.id):
    return bool(saved[info.id])
  return info.enabled_by_default
func _set_state(id: String,value: bool) -> void:
  if not (_state.get("enabled",null) is Dictionary):
    _state["enabled"]={}
  _state["enabled"][id]=value
  _save_state()
func _load_state() -> void:
  _state={ "enabled": {} }
  if not FileAccess.file_exists(STATE_PATH):
    return
  var text:=FileAccess.get_file_as_string(STATE_PATH)
  var parser:=JSON.new()
  if parser.parse(text)==OK and parser.data is Dictionary:
    _state=parser.data
  if not (_state.get("enabled",null) is Dictionary):
    _state["enabled"]={}
func _save_state() -> void:
  var file:=FileAccess.open(STATE_PATH,FileAccess.WRITE)
  if file==null:
    return
  file.store_string(JSON.stringify(_state,"\t"))
  file.close()
func self_test() -> void:
  var lines: Array=[]
  var failures: Array=[]
  lines.append("ApocryphaKit %s self-test" % KIT_VERSION)
  lines.append("engine     : %s" % Engine.get_version_info().get("string","?"))
  lines.append("executable : %s" % OS.get_executable_path())
  lines.append("mods dir   : %s" % mods_dir)
  lines.append("mods found : %d" % mods.size())
  for info in mods:
    lines.append("  * %s v%s by %s -> %s" % [info.id,info.version,info.author,info.status_text()])
  lines.append("load order : %s" % ", ".join(load_order))
  var saved_state: Dictionary=_state.duplicate(true)
  for id in by_id.keys():
    var disabled_info=by_id[id]
    if not disabled_info.enabled and disabled_info.errors.is_empty():
      lines.append("  (enabling %s for this test run)" % id)
      enable(id)
  if by_id.has("FPSMod"):
    lines.append("mod load   : FPSMod %s" % ("loaded" if by_id["FPSMod"].loaded else "FAILED"))
    if not by_id["FPSMod"].loaded:
      failures.append("FPSMod did not load")
  else:
    lines.append("mod load   : no mods installed (mod checks skipped)")
  var dependency_pairs:=0
  for id in load_order:
    var dependent=by_id[id]
    for dep in dependent.depends:
      dependency_pairs += 1
      var dep_id:=str(dep.get("id",""))
      var dep_index:=load_order.find(dep_id)
      if dep_index==-1 or dep_index > load_order.find(id):
        failures.append("dependency '%s' is not loaded before '%s'" % [dep_id,id])
      elif not by_id[dep_id].loaded:
        failures.append("dependency '%s' of '%s' is not loaded" % [dep_id,id])
  lines.append("dependencies: %d checked" % dependency_pairs)
  if by_id.has("FPSMod"):
    var fps=by_id["FPSMod"]
    lines.append("cache      : %s" % fps.zip_path.get_file())
    if not FileAccess.file_exists(fps.zip_path):
      failures.append("cache zip missing")
    else:
      var before: String=fps.hash
      _mount(fps)
      if before != fps.hash:
        failures.append("hash not stable across remount")
  var fake:=Control.new()
  fake.name="ApocryphaSelfTestMenu"
  var box:=VBoxContainer.new()
  fake.add_child(box)
  var settings:=Button.new()
  settings.text="SETTINGS"
  box.add_child(settings)
  var crash:=Button.new()
  crash.text="CRASH LOGS"
  box.add_child(crash)
  get_tree().root.add_child(fake)
  await get_tree().process_frame
  var mods_button:=MenuInjector.install(fake,Callable(self,"open_menu"))
  var order: Array=[]
  for child in box.get_children():
    order.append(str(child.name))
  lines.append("menu order : %s" % " | ".join(order))
  if mods_button==null:
    failures.append("MODS button was not injected")
  else:
    var mods_index:=mods_button.get_index()
    var crash_index:=crash.get_index()
    var settings_index:=settings.get_index()
    if mods_index != settings_index + 1:
      failures.append("MODS is not directly after SETTINGS")
    if crash_index != mods_index + 1:
      failures.append("MODS is not directly before CRASH LOGS")
    if mods_button.text != "MODS":
      failures.append("injected button has wrong label")
  _ensure_menu()
  if _menu != null:
    _menu.call("set_query","")
    await get_tree().process_frame
    var total: int=_menu.call("row_count")
    _menu.call("set_query","mammoth")
    await get_tree().process_frame
    var filtered: int=_menu.call("row_count")
    _menu.call("set_query","zzz-no-such-mod")
    await get_tree().process_frame
    var none: int=_menu.call("row_count")
    lines.append("menu rows  : %d total, %d matching 'mammoth', %d matching nonsense" % [total,filtered,none])
    if total > 0:
      if filtered != 1:
        failures.append("search by author returned %d rows" % filtered)
      if none != 0:
        failures.append("search for a non-existent mod returned %d rows" % none)
    else:
      lines.append("             (no mods installed - filtering checks skipped)")
    _menu.call("set_query","")
  fake.queue_free()
  var waited:=0.0
  while waited < 3.0:
    var live=_menu_button_ref.get_ref() if _menu_button_ref != null else null
    if live != null and is_instance_valid(live) and (live as Node).is_inside_tree():
      break
    await get_tree().create_timer(0.25).timeout
    waited += 0.25
  var live_button=_menu_button_ref.get_ref() if _menu_button_ref != null else null
  if live_button != null and is_instance_valid(live_button):
    var parent:=(live_button as Node).get_parent()
    var labels: Array=[]
    for child in parent.get_children():
      if child is Button:
        labels.append((child as Button).text)
    lines.append("game menu  : MODS injected - %s" % " | ".join(labels))
  else:
    lines.append("game menu  : not exposed in this headless boot (synthetic menu test above still covers injection)")
  if by_id.has("FPSMod"):
    var fps=by_id["FPSMod"]
    var probe: String=fps.dir_path.path_join("main.gd")
    var pristine: String=FileAccess.get_file_as_string(probe)
    var pristine_hash: String=fps.hash
    var handle:=FileAccess.open(probe,FileAccess.WRITE)
    if handle != null:
      handle.store_string(pristine + "\n# apocrypha live reload probe\n")
      handle.close()
    var waited_live:=0.0
    while waited_live < 5.0 and fps.hash==pristine_hash:
      await get_tree().create_timer(0.25).timeout
      waited_live += 0.25
    var recompiled: bool=fps.hash != pristine_hash and fps.loaded
    lines.append("live reload: %s after %.2fs" % ["recompiled" if recompiled else "NOT detected",waited_live])
    if not recompiled:
      failures.append("live reload did not recompile a changed mod")
    var restore:=FileAccess.open(probe,FileAccess.WRITE)
    if restore != null:
      restore.store_string(pristine)
      restore.close()
    reload_mod("FPSMod")
    if by_id["FPSMod"].hash != pristine_hash:
      failures.append("mod did not return to its pristine hash after restore")
    else:
      lines.append("cache reuse: pristine pack reused from %s" % by_id["FPSMod"].zip_path.get_file())
  lines.append("")
  if failures.is_empty():
    lines.append("SELFTEST RESULT: PASS")
  else:
    for failure in failures:
      lines.append("SELFTEST FAILURE: %s" % failure)
    lines.append("SELFTEST RESULT: FAIL (%d)" % failures.size())
  var report:="\n".join(lines)
  print("\n" + report)
  var file:=FileAccess.open("user://apocrypha/selftest.log",FileAccess.WRITE)
  if file != null:
    file.store_string(report + "\n")
    file.close()
  _state=saved_state
  _save_state()
  await get_tree().process_frame
  get_tree().quit(0 if failures.is_empty() else 1)
func shutdown() -> void:
  _shutting_down=true
  for info in mods:
    if info.loaded:
      _stop(info)
  _save_state()
func _log(message: String) -> void:
  print("[apocrypha] %s" % message)
