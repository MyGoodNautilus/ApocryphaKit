extends Node
const KIT_SCRIPT:=preload("res://apocrypha/kit.gd")
var kit: Node=null
func _ready() -> void:
  process_mode=Node.PROCESS_MODE_ALWAYS
  _deferred_start.call_deferred()
func _deferred_start() -> void:
  var selftest:=false
  for argument in OS.get_cmdline_user_args():
    if argument=="--apocrypha-selftest":
      selftest=true
  kit=KIT_SCRIPT.new()
  kit.name="ApocryphaKitCore"
  add_child(kit)
  kit.setup()
  if selftest:
    await kit.self_test()
func _notification(what: int) -> void:
  if what==NOTIFICATION_WM_CLOSE_REQUEST and kit != null:
    kit.shutdown()
