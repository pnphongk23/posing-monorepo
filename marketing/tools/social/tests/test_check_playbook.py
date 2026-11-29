import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import check_playbook as cp  # noqa: E402

FIXTURES = Path(__file__).parent / "fixtures" / "playbook"
REPO = Path(__file__).resolve().parents[4]


def errors_of(name):
    return cp.check((FIXTURES / name).read_text(encoding="utf-8"))


def test_valid_playbook_passes():
    assert errors_of("valid.md") == []


def test_bullet_without_a_url_fails_and_names_the_line():
    errors = errors_of("missing-url.md")
    assert len(errors) == 1
    assert "không có link nguồn" in errors[0] and "@stronger_gymapp mở bằng meme" in errors[0]


def test_six_lines_under_try_now_fail_five_pass():
    errors = errors_of("try-now-six.md")
    assert errors == ["mục 'Thử ngay tuần này' có 6 dòng, tối đa 5"]
    five = (FIXTURES / "try-now-six.md").read_text(encoding="utf-8").replace("- b12: rút caption còn một dòng\n", "")
    assert cp.check(five) == []


def test_a_link_on_a_continuation_line_counts_for_its_bullet():
    text = (FIXTURES / "valid.md").read_text(encoding="utf-8")
    assert "(xem https://www.tiktok.com/@crsel.app" in text  # the fixture has this case
    assert cp.check(text) == []


def test_prose_in_marketing_or_product_is_rejected_because_it_has_no_link():
    text = (FIXTURES / "valid.md").read_text(encoding="utf-8").replace("## Product\n", "## Product\nĐối thủ đang tăng trưởng nhanh.\n")
    errors = cp.check(text)
    assert len(errors) == 1 and "chỉ nhận bullet" in errors[0]


def test_missing_required_sections_are_reported():
    text = "# T\n\n## Marketing\n- ý https://x.com/a/status/1\n"
    errors = cp.check(text)
    assert set(errors) == {"thiếu mục '## tóm tắt'", "thiếu mục '## product'",
                           "thiếu mục '## thử ngay tuần này'", "thiếu mục '## nguồn lỗi/thiếu'"}


def test_html_comments_do_not_count_as_lines_or_bullets():
    text = (FIXTURES / "valid.md").read_text(encoding="utf-8").replace(
        "## Product\n", "## Product\n<!-- - ý chưa có link -->\n")
    assert cp.check(text) == []


def test_the_shipped_template_has_the_structure_the_checker_wants():
    template = REPO / "marketing" / "playbook" / "TEMPLATE.md"
    assert cp.check(template.read_text(encoding="utf-8")) == []


def test_cli_exit_codes(tmp_path, capsys):
    bad = tmp_path / "bad.md"
    bad.write_text((FIXTURES / "missing-url.md").read_text(encoding="utf-8"), encoding="utf-8")
    assert cp.main([str(FIXTURES / "valid.md")]) == 0
    assert cp.main([str(bad)]) == 1
    assert cp.main([]) == 2
    assert "FAIL" in capsys.readouterr().out
