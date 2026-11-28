extends Control
const COL_BLACK:=Color("#000000")
const COL_WHITE:=Color("#ffffff")
var kit: Node=null
var _rows: VBoxContainer
var _search: LineEdit
var _status: Label
var _query:=""
var _shown:=0
var _placeholder: Texture2D=null
var _previous_mouse_mode:=Input.MOUSE_MODE_VISIBLE
func bind(p_kit: Node) -> void:
  kit=p_kit
func use_game_font(source: Control) -> void:
  if source==null:
    return
  var font: Font=source.get_theme_font("font")
  if font==null:
    return
  var custom:=Theme.new()
  custom.default_font=font
  var size: int=source.get_theme_font_size("font_size")
  if size > 0:
    custom.default_font_size=size
  theme=custom
func _ready() -> void:
  set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
  mouse_filter=Control.MOUSE_FILTER_STOP
  process_mode=Node.PROCESS_MODE_ALWAYS
  visible=false
  _build()
  if kit != null:
    kit.connect("mods_changed",Callable(self,"_on_mods_changed"))
  refresh()
func open() -> void:
  _previous_mouse_mode=Input.get_mouse_mode()
  Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
  visible=true
  if _search != null:
    _search.grab_focus()
  refresh()
func close() -> void:
  visible=false
  Input.set_mouse_mode(_previous_mouse_mode)
func _build() -> void:
  var backdrop:=ColorRect.new()
  backdrop.color=Color(0,0,0,0.92)
  backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
  add_child(backdrop)
  var margin:=MarginContainer.new()
  margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
  margin.add_theme_constant_override("margin_left",72)
  margin.add_theme_constant_override("margin_right",72)
  margin.add_theme_constant_override("margin_top",48)
  margin.add_theme_constant_override("margin_bottom",48)
  add_child(margin)
  var panel:=PanelContainer.new()
  panel.add_theme_stylebox_override("panel",_frame(2,22))
  margin.add_child(panel)
  var column:=VBoxContainer.new()
  column.add_theme_constant_override("separation",14)
  panel.add_child(column)
  column.add_child(_build_header())
  var scroll:=ScrollContainer.new()
  scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
  scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
  column.add_child(scroll)
  _rows=VBoxContainer.new()
  _rows.size_flags_horizontal=Control.SIZE_EXPAND_FILL
  _rows.add_theme_constant_override("separation",4)
  scroll.add_child(_rows)
  _status=Label.new()
  _status.add_theme_font_size_override("font_size",12)
  _status.add_theme_color_override("font_color",COL_WHITE)
  column.add_child(_status)
func _build_header() -> HBoxContainer:
  var header:=HBoxContainer.new()
  header.add_theme_constant_override("separation",16)
  var title:=Label.new()
  title.text="MODS"
  title.add_theme_font_size_override("font_size",30)
  title.add_theme_color_override("font_color",COL_WHITE)
  header.add_child(title)
  var spacer:=Control.new()
  spacer.size_flags_horizontal=Control.SIZE_EXPAND_FILL
  header.add_child(spacer)
  _search=LineEdit.new()
  _search.placeholder_text="Search"
  _search.clear_button_enabled=true
  _search.custom_minimum_size=Vector2(240,34)
  _search.add_theme_color_override("font_color",COL_WHITE)
  _search.add_theme_color_override("font_placeholder_color",COL_WHITE)
  _search.add_theme_color_override("caret_color",COL_WHITE)
  _search.add_theme_color_override("selection_color",Color("#3a3a3a"))
  _search.add_theme_stylebox_override("normal",_field(1))
  _search.add_theme_stylebox_override("focus",_field(2))
  _search.text_changed.connect(_on_search)
  header.add_child(_search)
  var close_button:=Button.new()
  close_button.text="X"
  close_button.flat=true
  close_button.custom_minimum_size=Vector2(32,32)
  close_button.add_theme_font_size_override("font_size",18)
  var empty:=StyleBoxEmpty.new()
  for state in ["normal","hover","pressed","focus","disabled"]:
    close_button.add_theme_stylebox_override(state,empty)
  for key in ["font_color","font_hover_color","font_pressed_color","font_focus_color"]:
    close_button.add_theme_color_override(key,COL_WHITE)
  close_button.pressed.connect(close)
  header.add_child(close_button)
  return header
func _build_row(info) -> PanelContainer:
  var panel:=PanelContainer.new()
  panel.add_theme_stylebox_override("panel",_frame(1,10))
  panel.size_flags_horizontal=Control.SIZE_EXPAND_FILL
  var row:=HBoxContainer.new()
  row.add_theme_constant_override("separation",14)
  panel.add_child(row)
  var thumbnail:=TextureRect.new()
  thumbnail.custom_minimum_size=Vector2(56,56)
  thumbnail.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
  thumbnail.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
  thumbnail.texture=kit.thumbnail_for(info) if kit.thumbnail_for(info) != null else _get_placeholder()
  thumbnail.tooltip_text=info.thumbnail_rel
  row.add_child(thumbnail)
  var column:=VBoxContainer.new()
  column.size_flags_horizontal=Control.SIZE_EXPAND_FILL
  column.size_flags_vertical=Control.SIZE_SHRINK_CENTER
  column.add_theme_constant_override("separation",2)
  row.add_child(column)
  var head:=HBoxContainer.new()
  head.add_theme_constant_override("separation",8)
  column.add_child(head)
  var name_label:=Label.new()
  name_label.text=info.name
  name_label.add_theme_font_size_override("font_size",16)
  name_label.add_theme_color_override("font_color",COL_WHITE)
  head.add_child(name_label)
  var meta:=Label.new()
  meta.text="v%s  |  %s" % [info.version,info.author]
  meta.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
  meta.add_theme_font_size_override("font_size",12)
  meta.add_theme_color_override("font_color",COL_WHITE)
  head.add_child(meta)
  if not info.description.is_empty():
    var description:=Label.new()
    description.text=info.description
    description.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    description.add_theme_font_size_override("font_size",12)
    description.add_theme_color_override("font_color",COL_WHITE)
    column.add_child(description)
  var diagnostics: String=info.all_diagnostics()
  if not diagnostics.is_empty():
    var problem:=Label.new()
    problem.text=diagnostics
    problem.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
    problem.add_theme_font_size_override("font_size",12)
    problem.add_theme_color_override("font_color",COL_WHITE)
    column.add_child(problem)
  row.add_child(_build_toggle(info))
  return panel
func _build_toggle(info) -> Button:
  var toggle:=Button.new()
  toggle.toggle_mode=true
  toggle.set_pressed_no_signal(info.enabled)
  toggle.text="ON" if info.enabled else "OFF"
  toggle.tooltip_text="Enable or disable %s" % info.name
  toggle.custom_minimum_size=Vector2(58,28)
  toggle.size_flags_vertical=Control.SIZE_SHRINK_CENTER
  toggle.add_theme_font_size_override("font_size",11)
  for key in ["font_color","font_hover_color","font_pressed_color","font_focus_color"]:
    toggle.add_theme_color_override(key,COL_WHITE)
  for state in ["normal","hover","pressed","focus"]:
    toggle.add_theme_stylebox_override(state,_frame(1,4))
  toggle.toggled.connect(_on_toggle.bind(info))
  toggle.toggled.connect(func(on: bool) -> void: toggle.text="ON" if on else "OFF")
  return toggle
func refresh() -> void:
  if _rows==null or kit==null:
    return
  for child in _rows.get_children():
    _rows.remove_child(child)
    child.queue_free()
  _shown=0
  for info in kit.mods:
    if _matches(info):
      _rows.add_child(_build_row(info))
      _shown += 1
  if _shown==0:
    var empty:=Label.new()
    empty.text="No mods match \"%s\"" % _query if not kit.mods.is_empty() else "No mods installed. Drop mod folders into %s" % kit.mods_dir
    empty.add_theme_color_override("font_color",COL_WHITE)
    empty.add_theme_font_size_override("font_size",13)
    _rows.add_child(empty)
  if _status != null:
    _status.text=_status_text()
func _status_text() -> String:
  var total: int=kit.mods.size()
  var loaded: int=kit.loaded_count()
  var broken: int=0
  for info in kit.mods:
    if not info.errors.is_empty() or not info.load_error.is_empty():
      broken += 1
  var text:="%d mod%s  |  %d loaded" % [total,"" if total==1 else "s",loaded]
  if broken > 0:
    text += "  |  %d with problems" % broken
  return text
func row_count() -> int:
  return _shown
func set_query(query: String) -> void:
  _query=query
  if _search != null and _search.text != query:
    _search.text=query
  refresh()
func _matches(info) -> bool:
  if _query.is_empty():
    return true
  var haystack:="%s %s %s %s %s" % [info.id,info.name,info.author,info.version,info.description]
  return haystack.to_lower().contains(_query.to_lower())
func _on_search(text: String) -> void:
  _query=text.strip_edges()
  refresh()
func _on_toggle(pressed: bool,info) -> void:
  if kit==null or info.enabled==pressed:
    return
  if pressed:
    kit.enable(info.id)
  else:
    kit.disable(info.id)
func _on_mods_changed() -> void:
  refresh.call_deferred()
func _get_placeholder() -> Texture2D:
  if _placeholder==null:
    var image:=Image.create(56,56,false,Image.FORMAT_RGBA8)
    image.fill(COL_BLACK)
    _placeholder=ImageTexture.create_from_image(image)
  return _placeholder
func _frame(width: int,inset: int) -> StyleBoxFlat:
  var style:=StyleBoxFlat.new()
  style.bg_color=COL_BLACK
  style.border_color=COL_WHITE
  style.set_border_width_all(width)
  style.set_corner_radius_all(0)
  style.set_content_margin_all(inset)
  return style
func _field(width: int) -> StyleBoxFlat:
  var style:=_frame(width,6)
  return style
func _unhandled_input(event: InputEvent) -> void:
  if visible and event.is_action_pressed("ui_cancel"):
    close()
    get_viewport().set_input_as_handled()
