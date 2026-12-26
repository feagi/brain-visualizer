extends RefCounted
## What a newcomer types must lead to the right page of the guide.

const EXPECTED: Dictionary = { # typed: part of "page > section" that may come first
	"conections": "Connect",
	"colours": "Color",
	"webcam": "Camera|Robot or Sensor|Vision",
	"memorys": "Memory",
	"how do i zoom": "Camera|Navigat|Circuit Builder",
	"save my project": "Saving",
	"undo": "Undo",
	"deleting": "Delete|One Area",
	"how do i delete something": "Delete|One Area",
	"connecting two areas": "Connect",
	"why is my neuron not firing": "Why a Neuron Fires",
	"shortcut keys": "Where to Start|Shortcut|Reference",
	"camera": "Camera",
	"robots": "Robot",
	"change size of area": "Resizing",
	"zoom": "Moving the Camera",
	"delete an area": "One Area",
	"copy area": "One Area",
	"rename": "Summary",
	"connect areas": "Quick Connect",
	"learning": "Mapping Connections > Learning",
	"make neuron fire": "Picking and Firing",
	"move area": "Tidying",
	"speed": "Status Bar",
}


func run() -> int:
	var guide: WindowGuide = WindowGuide.new()
	guide._groups = []
	for path in guide._collect_markdown_files(guide.guides_directory):
		var outline: Dictionary = GuideMarkdownView.extract_outline(FileAccess.get_file_as_string(path))
		var sections: Array[Dictionary] = []
		for section in outline["sections"]:
			sections.append({"title": str(section["title"]), "heading": str(section["heading"]), "body": str(section["body"]).to_lower()})
		guide._groups.append({"title": str(outline["title"]), "path": path, "sections": sections})
	guide._collect_words()
	var failures := 0
	for typed: String in EXPECTED:
		var found: Dictionary = guide.best_match(typed)
		var where := "%s > %s" % [found.get("page", ""), found.get("title", "nothing")]
		var ok: bool = Array(str(EXPECTED[typed]).split("|")).any(func(part: String) -> bool: return where.containsn(part))
		print("%s: %s -> %s" % ["ok" if ok else "FAIL", typed, where])
		if not ok:
			failures += 1
	guide.free()
	return failures
