extends SceneTree
## Local headless test runner for RePhoenix.
## Run with: godot --headless --script res://tests/run_tests.gd

const TEST_SCRIPTS: Array[String] = [
	"res://tests/test_foundation.gd",
	"res://tests/test_content_store.gd",
	"res://tests/test_extractors.gd",
	"res://tests/test_import_pipeline.gd",
	"res://tests/test_recovery.gd",
	"res://tests/test_script_parser.gd",
	"res://tests/test_scenario_runner.gd",
	"res://tests/test_sseq_synth.gd",
	"res://tests/test_save_service.gd",
]


var _ran := false


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true
	_run_all()
	return true


func _run_all() -> void:
	var total_passed := 0
	var total_failed := 0
	for script_path: String in TEST_SCRIPTS:
		var script := load(script_path) as GDScript
		if script == null:
			push_error("Failed to load test script: %s" % script_path)
			total_failed += 1
			continue
		var suite: RefCounted = script.new()
		var methods: Array[String] = []
		for info: Dictionary in suite.get_method_list():
			var name: String = info["name"]
			if name.begins_with("test_"):
				methods.append(name)
		methods.sort()
		print("Running %s (%d tests)" % [script_path, methods.size()])
		for method_name: String in methods:
			var failures_before: int = suite.get_failure_count()
			suite.call(method_name, self)
			var failures_after: int = suite.get_failure_count()
			if failures_after == failures_before:
				total_passed += 1
				print("  [PASS] %s" % method_name)
			else:
				total_failed += 1
				print("  [FAIL] %s" % method_name)
				for msg: String in suite.get_recent_failures(failures_after - failures_before):
					print("         -> %s" % msg)

	print("\nSummary: %d passed, %d failed" % [total_passed, total_failed])
	quit(0 if total_failed == 0 else 1)
