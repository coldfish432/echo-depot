extends TestCase
## 双语：源码里每条中文字符串都有英文翻译，占位符一致；内置关卡和章节都有英文名。

const EnStrings := preload("res://i18n/en.gd")
const SKIP := ["res://tests", "res://tools", "res://i18n"]


static func _scan(dir: String, out: Array) -> void:
	for s in SKIP:
		if dir.begins_with(s):
			return
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		if not d.begins_with("."):
			_scan(dir.path_join(d), out)


static func _strip_comment(line: String) -> String:
	var out := ""
	var quote := ""
	var prev := ""
	for ch in line:
		if quote != "":
			out += ch
			if ch == quote and prev != "\\":
				quote = ""
		elif ch == "\"" or ch == "'":
			quote = ch
			out += ch
		elif ch == "#":
			break
		else:
			out += ch
		prev = ch
	return out


static func _has_cjk(s: String) -> bool:
	for i in s.length():
		var c := s.unicode_at(i)
		if (c >= 0x4e00 and c <= 0x9fff) or (c >= 0x3000 and c <= 0x303f) or (c >= 0xff00 and c <= 0xffef):
			return true
	return false


static func _placeholders(s: String) -> Array:
	var r := RegEx.create_from_string("%[ds%]")
	var out: Array = []
	for m in r.search_all(s):
		out.append(m.get_string())
	return out


func test_every_chinese_string_has_english() -> void:
	var files: Array = []
	_scan("res://", files)
	var re := RegEx.create_from_string("\"((?:[^\"\\\\]|\\\\.)*)\"")
	var missing: Array = []
	var n := 0
	for f in files:
		for line in FileAccess.get_file_as_string(f).split("\n"):
			for m in re.search_all(_strip_comment(line)):
				var s := m.get_string(1)
				if not _has_cjk(s):
					continue
				n += 1
				if not EnStrings.TABLE.has(s):
					missing.append("%s: %s" % [f.get_file(), s])
	check(n > 100, "found strings")
	for m in missing:
		failures.append("missing en: " + m)


func test_placeholders_match() -> void:
	for k in EnStrings.TABLE:
		eq(_placeholders(EnStrings.TABLE[k]), _placeholders(k), "placeholders in '%s'" % k)


func test_levels_have_english_names() -> void:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://levels/chapters.json"))
	for ch in d["chapters"]:
		check(str(ch.get("title_en", "")) != "", "chapter en title " + str(ch["id"]))
		for file in ch["levels"]:
			var l := LevelData.from_json(FileAccess.get_file_as_string("res://levels/" + file))
			check(l.title_en != "", "level en title " + l.id)


func test_locale_switch_translates() -> void:
	var t := Translation.new()
	t.locale = "en"
	for k in EnStrings.TABLE:
		t.add_message(k, EnStrings.TABLE[k])
	eq(str(t.get_message("继续")), "Continue")
