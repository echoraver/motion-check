extends RefCounted
## Motion Check: pass/fail rules and the HTML report.


## rules: kind -> most flags of that kind allowed (minor flags don't count), e.g. {"POP": 0, "CLIP": 0, "GHOST": 2}.
## "*" applies to every kind not named. expect: kind -> fewest flags of that kind there must be (minor ones count), for
## tests that plant a glitch and make sure it is caught. Returns [passed, reasons].
static func judge(flags: Array, rules: Dictionary, expect := {}) -> Array:
	var why := []
	var all := {}
	for fl in flags:
		all[fl.kind] = int(all.get(fl.kind, 0)) + 1
	for k in expect:
		if int(all.get(k, 0)) < int(expect[k]):
			why.append("%s %d (expected at least %d)" % [k, int(all.get(k, 0)), int(expect[k])])
	if rules.is_empty():
		return [why.is_empty(), why]
	var counts := {}
	for fl in flags:
		if not fl.minor:
			counts[fl.kind] = int(counts.get(fl.kind, 0)) + 1
	for k in counts:
		var lim = rules.get(k, rules.get("*", null))
		if lim != null and counts[k] > int(lim):
			why.append("%s %d (allowed %d)" % [k, counts[k], int(lim)])
	return [why.is_empty(), why]


static func _esc(s: String) -> String:
	return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


## Writes out/report.html next to strip.png (and worst.png, ref_*.png). Everything is a relative link, so the folder
## can be zipped or attached as it is.
static func html(out: String, d: Dictionary) -> void:
	var h := PackedStringArray()
	h.append("<!doctype html><html><head><meta charset='utf-8'><title>Motion Check: %s</title>" % _esc(d.name))
	h.append("<style>body{background:#16171a;color:#ddd;font:15px/1.45 system-ui,sans-serif;margin:24px;max-width:1500px}" +
		"h1{font-size:22px;margin:0 0 4px}h2{font-size:17px;margin:28px 0 8px;color:#fff}img{max-width:100%;border-radius:4px}" +
		"table{border-collapse:collapse;width:100%}td,th{padding:4px 8px;border-bottom:1px solid #333;text-align:left}" +
		".pass{color:#7d7}.fail{color:#f77}.minor{color:#c96}.major{color:#f88}.refs img{height:220px;margin-right:8px}" +
		"pre{white-space:pre-wrap;background:#1e2024;padding:10px;border-radius:4px}</style></head><body>")
	h.append("<h1>%s</h1>" % _esc(d.name))
	h.append("<div class='%s'>%s</div>" % ["pass" if d.passed else "fail",
		("PASS" if d.passed else "FAIL: " + _esc(", ".join(d.why))) if d.has_rules else "no pass/fail rules set"])
	h.append("<div>%s</div>" % _esc(d.what))
	if d.notes != "":
		h.append("<h2>Notes for this move</h2><pre>%s</pre>" % _esc(d.notes))
	if d.refs.size() > 0:
		h.append("<h2>Reference</h2><div class='refs'>")
		for r in d.refs:
			h.append("<img src='%s'>" % r)
		h.append("</div>")
	h.append("<h2>Frames</h2><a href='strip.png'><img src='strip.png'></a>")
	if FileAccess.file_exists(out.path_join("worst.png")):
		h.append("<h2>Worst frame</h2><img src='worst.png' style='max-width:900px'>")
	h.append("<h2>Summary</h2><ul>")
	for s in d.summary:
		h.append("<li>%s</li>" % _esc(s))
	h.append("</ul>")
	if d.transitions.size() > 0:
		h.append("<h2>Transitions</h2><table><tr><th>frame</th><th>time</th><th>from</th><th>to</th><th>biggest jump</th></tr>")
		for t in d.transitions:
			h.append("<tr class='%s'><td>%d</td><td>%+.2f s</td><td>%s</td><td>%s</td><td>%.1f cm (%s)</td></tr>" % [
				"major" if t.bad else "", t.f, t.t, _esc(t.from), _esc(t.to), t.jump, t.role])
		h.append("</table>")
	h.append("<h2>Flags, worst first</h2><table><tr><th>frame</th><th>time</th><th>span</th><th>flag</th></tr>")
	for fl in d.flags:
		h.append("<tr class='%s'><td>%d</td><td>%+.2f s</td><td>%s</td><td>%s</td></tr>" % ["minor" if fl.minor else "major",
			fl.f, fl.t, "" if fl.f0 == fl.f1 else "%d-%d" % [fl.f0, fl.f1], _esc(fl.text)])
	h.append("</table><h2>Settings</h2><pre>%s</pre></body></html>" % _esc(d.settings))
	var fa := FileAccess.open(out.path_join("report.html"), FileAccess.WRITE)
	fa.store_string("\n".join(h))
	fa.close()
