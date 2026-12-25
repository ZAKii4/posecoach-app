.PHONY: data train eval export shoot-report test lint test-tz

# Pipeline targets fail on purpose until implemented: never fake a success.
data:
	PYTHONPATH=lab uv run python lab/extract/urfd.py
	PYTHONPATH=lab uv run python lab/data/validate.py data/external/urfd/*.csv

eval:
	PYTHONPATH=lab uv run python lab/eval/run_all.py

# Exercise classifier: synthetic prototype until the filmed people exist (decision A6).
train:
	PYTHONPATH=lab uv run python lab/train/train_classifier.py

export:
	PYTHONPATH=lab uv run python lab/train/export.py

# Filming day: checks, every evaluation, figures, docs/results/shoot_summary.md. Freezes nothing.
shoot-report:
	PYTHONPATH=lab uv run python lab/eval/shoot_day.py

test:
	uv run pytest -q

lint:
	uv run ruff check .
	uv run ruff format --check .

# Dart suite under time zones with daylight saving (dates are local calendar days).
test-tz:
	cd app && for tz in Europe/Paris America/New_York Africa/Casablanca; do \
		echo "== $$tz"; TZ=$$tz flutter test || exit 1; done
