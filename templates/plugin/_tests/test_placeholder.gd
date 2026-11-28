# test_placeholder.gd
# 模板占位测试：复制到新插件仓库后，请改名成 test_<功能>.gd 并把断言换成真实检查。
#
# 运行（插件已被注入内核项目的 plugins/<id>/，等价于 smoke.yml 的“组件测试”步骤）：
#   <godot> --headless --path <core> res://plugins/<id>/_tests/test_placeholder.tscn
#
# 约定：成功 quit(0)、失败 quit(1)，与各插件既有 _tests 保持一致。

extends Node

var _failures: int = 0
var _checks: int = 0


func _ready() -> void:
	# 自定位：本脚本在 <插件根>/_tests/ 下，向上两层即插件根目录（避免硬编码 res://plugins/<id>）
	var plugin_dir: String = get_script().resource_path.get_base_dir().get_base_dir()
	var manifest_path: String = plugin_dir.path_join("plugin.json")

	_check(FileAccess.file_exists(manifest_path), "plugin.json 存在")
	if not FileAccess.file_exists(manifest_path):
		_finish()
		return

	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
	_check(typeof(data) == TYPE_DICTIONARY, "plugin.json 是合法 JSON 对象")
	if typeof(data) == TYPE_DICTIONARY:
		_check(not str(data.get("id", "")).is_empty(), "plugin.json 有 id")
		_check(not str(data.get("version", "")).is_empty(), "plugin.json 有 version")
		_check(not str(data.get("api_version", "")).is_empty(), "plugin.json 有 api_version")

		var provides: Dictionary = data.get("provides", {})
		for scene in provides.get("scenes", []):
			var rel: String = str(scene.get("scene", ""))
			_check(not rel.is_empty() and FileAccess.file_exists(plugin_dir.path_join(rel)),
				"provides.scenes 路径存在: " + rel)

	var plugin_script: String = plugin_dir.path_join("plugin.gd")
	_check(ResourceLoader.exists(plugin_script), "plugin.gd 可被加载")

	_finish()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		print("FAIL: ", message)


func _finish() -> void:
	if _failures == 0:
		print("[test_placeholder] 全部通过（%d 项断言）" % _checks)
		get_tree().quit(0)
	else:
		push_error("[test_placeholder] 失败 %d 项 / 共 %d 项断言" % [_failures, _checks])
		get_tree().quit(1)
