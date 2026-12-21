#!/usr/bin/env python3
"""Render the experiment report Markdown to a formatted Word document."""

from pathlib import Path
import re
import sys

from docx import Document
from docx.enum.section import WD_SECTION
from docx.enum.table import WD_CELL_VERTICAL_ALIGNMENT, WD_TABLE_ALIGNMENT
from docx.enum.text import WD_ALIGN_PARAGRAPH, WD_LINE_SPACING
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
from docx.shared import Cm, Pt, RGBColor


ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "实验报告_ARM_Cortex-M3_SoC的FPGA实现.md"
OUTPUT = ROOT / "实验报告_ARM_Cortex-M3_SoC的FPGA实现.docx"


def set_run_font(run, east="宋体", latin="Times New Roman", size=10.5,
                 bold=None, color=None):
    run.font.name = latin
    run._element.get_or_add_rPr().rFonts.set(qn("w:eastAsia"), east)
    run.font.size = Pt(size)
    if bold is not None:
        run.bold = bold
    if color is not None:
        run.font.color.rgb = RGBColor.from_string(color)


def set_style_font(style, east, latin, size, bold=None, color=None):
    style.font.name = latin
    style._element.get_or_add_rPr().rFonts.set(qn("w:eastAsia"), east)
    style.font.size = Pt(size)
    if bold is not None:
        style.font.bold = bold
    if color:
        style.font.color.rgb = RGBColor.from_string(color)


def shade(cell, fill):
    tc_pr = cell._tc.get_or_add_tcPr()
    shd = OxmlElement("w:shd")
    shd.set(qn("w:val"), "clear")
    shd.set(qn("w:color"), "auto")
    shd.set(qn("w:fill"), fill)
    tc_pr.append(shd)


def shade_paragraph(paragraph, fill="F2F2F2"):
    p_pr = paragraph._p.get_or_add_pPr()
    shd = OxmlElement("w:shd")
    shd.set(qn("w:val"), "clear")
    shd.set(qn("w:color"), "auto")
    shd.set(qn("w:fill"), fill)
    p_pr.append(shd)


def add_page_field(paragraph):
    run = paragraph.add_run()
    begin = OxmlElement("w:fldChar")
    begin.set(qn("w:fldCharType"), "begin")
    instr = OxmlElement("w:instrText")
    instr.set(qn("xml:space"), "preserve")
    instr.text = " PAGE "
    separate = OxmlElement("w:fldChar")
    separate.set(qn("w:fldCharType"), "separate")
    text = OxmlElement("w:t")
    text.text = "1"
    end = OxmlElement("w:fldChar")
    end.set(qn("w:fldCharType"), "end")
    run._r.extend([begin, instr, separate, text, end])
    set_run_font(run, size=9, color="666666")


def add_inline(paragraph, text, size=10.5, default_east="宋体",
               default_latin="Times New Roman", color=None):
    """Add text supporting **bold** and `inline code` spans."""
    tokens = re.split(r"(\*\*[^*]+?\*\*|`[^`]+?`)", text)
    for token in tokens:
        if not token:
            continue
        if token.startswith("**") and token.endswith("**"):
            run = paragraph.add_run(token[2:-2])
            set_run_font(run, default_east, default_latin, size, bold=True, color=color)
        elif token.startswith("`") and token.endswith("`"):
            run = paragraph.add_run(token[1:-1])
            set_run_font(run, "等线", "Consolas", size - 1, color="922B21")
        else:
            run = paragraph.add_run(token)
            set_run_font(run, default_east, default_latin, size, color=color)


def add_table(document, rows):
    # rows[0] is header, rows[1] is the Markdown alignment separator.
    data = [r for i, r in enumerate(rows) if i != 1]
    cols = len(data[0])
    table = document.add_table(rows=len(data), cols=cols)
    table.style = "Table Grid"
    table.alignment = WD_TABLE_ALIGNMENT.CENTER
    table.autofit = True
    for r_idx, row in enumerate(data):
        tr_pr = table.rows[r_idx]._tr.get_or_add_trPr()
        cant_split = OxmlElement("w:cantSplit")
        tr_pr.append(cant_split)
        if r_idx == 0:
            header_flag = OxmlElement("w:tblHeader")
            tr_pr.append(header_flag)
        for c_idx in range(cols):
            text = row[c_idx] if c_idx < len(row) else ""
            cell = table.cell(r_idx, c_idx)
            cell.vertical_alignment = WD_CELL_VERTICAL_ALIGNMENT.CENTER
            p = cell.paragraphs[0]
            p.paragraph_format.space_before = Pt(1)
            p.paragraph_format.space_after = Pt(1)
            p.paragraph_format.line_spacing = 1.05
            if r_idx < len(data) - 1:
                # Keep a small table on one page instead of orphaning its last row.
                p.paragraph_format.keep_with_next = True
            if r_idx == 0:
                p.alignment = WD_ALIGN_PARAGRAPH.CENTER
                text = text.replace("**", "")
                run = p.add_run(text)
                set_run_font(run, "黑体", "Arial", 9, bold=True, color="FFFFFF")
                shade(cell, "315D8A")
            else:
                add_inline(p, text, size=9)
                if r_idx % 2 == 0:
                    shade(cell, "F2F6FA")
    # A little breathing room after tables.
    after = document.add_paragraph()
    after.paragraph_format.space_after = Pt(2)
    after.paragraph_format.space_before = Pt(0)
    return table


def add_code_block(document, lines):
    for line in lines:
        p = document.add_paragraph()
        p.paragraph_format.left_indent = Cm(0.45)
        p.paragraph_format.right_indent = Cm(0.25)
        p.paragraph_format.space_before = Pt(0)
        p.paragraph_format.space_after = Pt(0)
        p.paragraph_format.line_spacing_rule = WD_LINE_SPACING.SINGLE
        p.paragraph_format.keep_together = True
        run = p.add_run(line if line else " ")
        set_run_font(run, "等线", "Consolas", 8.6)
        shade_paragraph(p)
    spacer = document.add_paragraph()
    spacer.paragraph_format.space_after = Pt(2)
    spacer.paragraph_format.space_before = Pt(0)


def setup_document():
    doc = Document()
    sec = doc.sections[0]
    sec.page_width = Cm(21.0)
    sec.page_height = Cm(29.7)
    sec.top_margin = Cm(2.15)
    sec.bottom_margin = Cm(1.9)
    sec.left_margin = Cm(2.35)
    sec.right_margin = Cm(2.15)
    sec.header_distance = Cm(0.8)
    sec.footer_distance = Cm(0.8)
    sec.different_first_page_header_footer = True

    normal = doc.styles["Normal"]
    set_style_font(normal, "宋体", "Times New Roman", 10.5)
    normal.paragraph_format.line_spacing = 1.32
    normal.paragraph_format.space_after = Pt(4)

    for name, east, latin, size, color, before, after in [
        ("Heading 1", "黑体", "Arial", 16, "17365D", 18, 9),
        ("Heading 2", "黑体", "Arial", 12.5, "1F4E79", 11, 5),
        ("Heading 3", "黑体", "Arial", 11, "2E75B6", 8, 4),
    ]:
        st = doc.styles[name]
        set_style_font(st, east, latin, size, bold=True, color=color)
        st.font.color.rgb = RGBColor.from_string(color)
        st.paragraph_format.space_before = Pt(before)
        st.paragraph_format.space_after = Pt(after)
        st.paragraph_format.keep_with_next = True

    header = sec.header.paragraphs[0]
    header.alignment = WD_ALIGN_PARAGRAPH.RIGHT
    hr = header.add_run("ARM Cortex-M3 SoC 的 FPGA 实现 · 实验报告")
    set_run_font(hr, size=8.5, color="777777")
    pb = OxmlElement("w:pBdr")
    bottom = OxmlElement("w:bottom")
    bottom.set(qn("w:val"), "single")
    bottom.set(qn("w:sz"), "4")
    bottom.set(qn("w:space"), "3")
    bottom.set(qn("w:color"), "B4C6E7")
    pb.append(bottom)
    header._p.get_or_add_pPr().append(pb)

    footer = sec.footer.paragraphs[0]
    footer.alignment = WD_ALIGN_PARAGRAPH.CENTER
    fr = footer.add_run("第 ")
    set_run_font(fr, size=9, color="666666")
    add_page_field(footer)
    fr2 = footer.add_run(" 页")
    set_run_font(fr2, size=9, color="666666")
    return doc


def add_cover(doc):
    for _ in range(2):
        p = doc.add_paragraph()
        p.paragraph_format.space_after = Pt(10)
    p = doc.add_paragraph()
    p.alignment = WD_ALIGN_PARAGRAPH.CENTER
    run = p.add_run("实　验　报　告")
    set_run_font(run, "黑体", "Arial", 22, bold=True, color="17365D")
    p.paragraph_format.space_after = Pt(34)

    p = doc.add_paragraph()
    p.alignment = WD_ALIGN_PARAGRAPH.CENTER
    run = p.add_run("ARM Cortex-M3 SoC 的 FPGA 实现")
    set_run_font(run, "黑体", "Arial", 25, bold=True)
    p.paragraph_format.space_after = Pt(8)

    p = doc.add_paragraph()
    p.alignment = WD_ALIGN_PARAGRAPH.CENTER
    run = p.add_run("基于 EGO1（XC7A35T）的移植、外设驱动与 UART Bootloader")
    set_run_font(run, "微软雅黑", "Arial", 13, color="404040")
    p.paragraph_format.space_after = Pt(54)

    fields = [
        ("实验题目", "ARM Cortex-M3 SoC 的 FPGA 实现"),
        ("组　　员", "____________________"),
        ("学　　号", "____________________"),
        ("课　　程", "____________________"),
        ("指导教师", "____________________"),
        ("实验日期", "2026 年 12 月"),
    ]
    for label, value in fields:
        p = doc.add_paragraph()
        p.alignment = WD_ALIGN_PARAGRAPH.CENTER
        p.paragraph_format.space_after = Pt(9)
        r1 = p.add_run(label + "：  ")
        set_run_font(r1, "黑体", "Arial", 12.5, bold=True)
        r2 = p.add_run(value)
        set_run_font(r2, "宋体", "Times New Roman", 12.5)

    for _ in range(3):
        doc.add_paragraph()
    p = doc.add_paragraph()
    p.alignment = WD_ALIGN_PARAGRAPH.CENTER
    p.paragraph_format.space_after = Pt(2)
    r = p.add_run("原始开源项目：whik / cortex_m3_on_xc7a100t")
    set_run_font(r, "微软雅黑", "Arial", 10.5, color="555555")
    p = doc.add_paragraph()
    p.alignment = WD_ALIGN_PARAGRAPH.CENTER
    r = p.add_run("https://github.com/whik/cortex_m3_on_xc7a100t.git")
    set_run_font(r, "Consolas", "Consolas", 10, color="1F4E79")
    p = doc.add_paragraph()
    p.alignment = WD_ALIGN_PARAGRAPH.CENTER
    r = p.add_run("本报告在上述项目基础上完成 EGO1 移植与功能扩展")
    set_run_font(r, "宋体", "Times New Roman", 9.5, color="666666")
    doc.add_page_break()


def table_split(line):
    return [x.strip() for x in line.strip().strip("|").split("|")]


def render_body(doc):
    lines = SOURCE.read_text(encoding="utf-8").splitlines()
    start = next(i for i, line in enumerate(lines) if line.strip() == "## 摘要")
    lines = lines[start:]
    i = 0
    paragraph_lines = []
    bullet_count = 0

    def flush_paragraph():
        nonlocal paragraph_lines
        if not paragraph_lines:
            return
        text = " ".join(x.strip() for x in paragraph_lines)
        p = doc.add_paragraph()
        p.alignment = WD_ALIGN_PARAGRAPH.JUSTIFY
        p.paragraph_format.first_line_indent = Pt(21)
        add_inline(p, text)
        paragraph_lines = []

    while i < len(lines):
        line = lines[i]
        stripped = line.strip()
        if stripped.startswith("```"):
            flush_paragraph()
            code = []
            i += 1
            while i < len(lines) and not lines[i].strip().startswith("```"):
                code.append(lines[i])
                i += 1
            add_code_block(doc, code)
            i += 1
            continue
        if stripped.startswith("|") and i + 1 < len(lines) and re.match(
                r"^\s*\|?\s*:?-{3,}", lines[i + 1]):
            flush_paragraph()
            # Keep a short lead-in such as "最终使用的引脚如下：" with its table.
            if doc.paragraphs:
                doc.paragraphs[-1].paragraph_format.keep_with_next = True
            rows = []
            while i < len(lines) and lines[i].strip().startswith("|"):
                rows.append(table_split(lines[i]))
                i += 1
            add_table(doc, rows)
            continue
        if stripped.startswith("#### "):
            flush_paragraph()
            p = doc.add_paragraph(style="Heading 3")
            add_inline(p, stripped[5:], size=11, default_east="黑体", default_latin="Arial")
            for r in p.runs:
                r.bold = True
            i += 1
            continue
        if stripped.startswith("### "):
            flush_paragraph()
            p = doc.add_paragraph(style="Heading 2")
            add_inline(p, stripped[4:], size=12.5, default_east="黑体", default_latin="Arial")
            for r in p.runs:
                r.bold = True
            i += 1
            continue
        if stripped.startswith("## "):
            flush_paragraph()
            p = doc.add_paragraph(style="Heading 1")
            add_inline(p, stripped[3:], size=16, default_east="黑体", default_latin="Arial")
            for r in p.runs:
                r.bold = True
            i += 1
            continue
        if stripped.startswith("- "):
            flush_paragraph()
            p = doc.add_paragraph()
            p.paragraph_format.left_indent = Cm(0.8)
            p.paragraph_format.first_line_indent = Cm(-0.42)
            p.paragraph_format.space_after = Pt(2.5)
            p.alignment = WD_ALIGN_PARAGRAPH.JUSTIFY
            add_inline(p, "• " + stripped[2:])
            i += 1
            continue
        m = re.match(r"^(\d+)\.\s+(.*)$", stripped)
        if m:
            flush_paragraph()
            p = doc.add_paragraph()
            p.paragraph_format.left_indent = Cm(0.8)
            p.paragraph_format.first_line_indent = Cm(-0.55)
            p.paragraph_format.space_after = Pt(3)
            p.alignment = WD_ALIGN_PARAGRAPH.JUSTIFY
            add_inline(p, m.group(1) + ". " + m.group(2))
            i += 1
            continue
        if stripped.startswith(">"):
            flush_paragraph()
            p = doc.add_paragraph()
            p.paragraph_format.left_indent = Cm(0.5)
            add_inline(p, stripped.lstrip("> ").strip(), size=9.5, color="555555")
            i += 1
            continue
        if not stripped:
            flush_paragraph()
            i += 1
            continue
        # Standalone captions and table titles are centered and bold.
        if re.match(r"^(表|图)\s*\d+", stripped):
            flush_paragraph()
            p = doc.add_paragraph()
            p.alignment = WD_ALIGN_PARAGRAPH.CENTER
            p.paragraph_format.space_after = Pt(5)
            add_inline(p, stripped.replace("**", ""), size=9.5, default_east="黑体",
                       default_latin="Arial")
            for r in p.runs:
                r.bold = True
            p.paragraph_format.keep_with_next = True
            i += 1
            continue
        paragraph_lines.append(line)
        i += 1
    flush_paragraph()


def main():
    doc = setup_document()
    add_cover(doc)
    render_body(doc)
    props = doc.core_properties
    props.title = "ARM Cortex-M3 SoC 的 FPGA 实现"
    props.subject = "基于 EGO1（XC7A35T）的移植、外设驱动与 UART Bootloader"
    props.author = ""
    props.keywords = "Cortex-M3; EGO1; XC7A35T; GPIO; UART; Bootloader; FPGA"
    props.comments = "原始开源项目：https://github.com/whik/cortex_m3_on_xc7a100t.git"
    doc.save(str(OUTPUT))
    print(f"wrote {OUTPUT} ({OUTPUT.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
