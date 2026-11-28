extends RefCounted
const MODS_NODE_NAME:="ApocryphaModsButton"
const SETTINGS_KEYS:=["settings","options"]
const CRASH_KEYS:=["crashlogs","crashlog","crashes","crash"]
static func install(root: Node,on_open: Callable) -> Button:
  if root==null:
    return null
  var settings:=_find_button(root,SETTINGS_KEYS)
  var crash:=_find_button(root,CRASH_KEYS)
  var anchor: Node=crash if crash != null else settings
  if anchor==null:
    return null
  var parent:=anchor.get_parent()
  if parent==null:
    return null
  var existing:=parent.get_node_or_null(MODS_NODE_NAME)
  if existing != null:
    return existing as Button
  var button:=_make_button(anchor,on_open)
  parent.add_child(button)
  if crash != null and crash.get_parent()==parent:
    parent.move_child(button,crash.get_index())
  else:
    parent.move_child(button,anchor.get_index() + 1)
  return button
static func _make_button(anchor: Node,on_open: Callable) -> Button:
  var button: Button
  if anchor is Button:
    button=(anchor as Button).duplicate(0) as Button
  else:
    button=Button.new()
    button.custom_minimum_size=Vector2(200,40)
  button.set_script(null)
  button.name=MODS_NODE_NAME
  button.text="MODS"
  button.tooltip_text="ApocryphaKit - installed mods"
  button.toggle_mode=false
  button.button_pressed=false
  button.shortcut=null
  button.disabled=false
  button.visible=anchor.visible
  button.focus_mode=Control.FOCUS_ALL
  button.mouse_filter=Control.MOUSE_FILTER_STOP
  if button.get_parent() != null:
    button.get_parent().remove_child(button)
  button.pressed.connect(on_open)
  return button
static func _find_button(root: Node,keys: Array) -> Button:
  if root==null:
    return null
  var stack: Array[Node]=[root]
  while not stack.is_empty():
    var node: Node=stack.pop_back()
    if node is BaseButton and node.name != MODS_NODE_NAME:
      var label:=_label_text(node)
      var normalised:=_normalise(label)
      var node_name:=_normalise(str(node.name))
      if (node is Button) and node.visible:
        for key in keys:
          if normalised==key or node_name==key:
            return node as Button
      elif node.visible:
        for key in keys:
          if node_name==key:
            return node as Button
    var children:=node.get_children()
    for i in range(children.size() - 1,-1,-1):
      stack.append(children[i])
  return null
static func _label_text(node: Node) -> String:
  if node is Button:
    return (node as Button).text
  for child in node.get_children():
    if child is Label:
      return (child as Label).text
    if child is RichTextLabel:
      return (child as RichTextLabel).text
    if child is Button:
      return (child as Button).text
  return ""
static func _normalise(text: String) -> String:
  var out:=""
  for i in text.length():
    var c:=text[i]
    if (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9"):
      out += c.to_lower()
  return out
