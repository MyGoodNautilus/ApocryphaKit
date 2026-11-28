extends RefCounted
var kit=null
var mod_id:=""
var mod_info=null
func _init(p_kit,p_info) -> void:
  kit=p_kit
  mod_id=p_info.id
  mod_info=p_info
func has_mod(other_id: String) -> bool:
  if kit==null:
    return false
  var info=kit.by_id.get(other_id)
  return info != null and info.loaded
func get_mod(other_id: String):
  return kit.get_mod_instance(other_id) if kit != null else null
func get_script(other_id: String,relative_path: String) -> Script:
  return kit.get_mod_script(other_id,relative_path) if kit != null else null
func load_texture(other_id: String,relative_path: String) -> Texture2D:
  return kit.load_mod_texture(other_id,relative_path) if kit != null else null
func emit(event_name: String,payload=null) -> void:
  if kit != null:
    kit.broadcast_event(mod_id,event_name,payload)
func hud() -> CanvasLayer:
  return kit.hud_layer() if kit != null else null
func game_dir() -> String:
  return kit.game_dir if kit != null else ""
func mod_dir() -> String:
  return mod_info.dir_path if mod_info != null else ""
func res_root() -> String:
  return kit.mod_res_root(mod_id) if kit != null else ""
func log(message: String) -> void:
  print("[Apocrypha:%s] %s" % [mod_id,message])
