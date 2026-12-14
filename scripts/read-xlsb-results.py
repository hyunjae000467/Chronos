import json
import math
import os
import sys

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(SCRIPT_DIR, "vendor"))

from pyxlsb import open_workbook


SHEET_NAMES = ["전체기준분석결과", "이과기준분석결과", "문과기준분석결과"]


def cell(values, index):
    return values[index] if index < len(values) else None


def text(value):
    return "" if value is None else str(value).strip()


def number(value):
    if value is None or isinstance(value, str) and not value.strip():
        return None
    try:
        result = float(value.replace(",", "") if isinstance(value, str) else value)
        return result if math.isfinite(result) else None
    except (TypeError, ValueError):
        return None


def read_workbook(filename):
    rows = []
    counts = {}
    with open_workbook(filename) as workbook:
        for sheet_name in SHEET_NAMES:
            if sheet_name not in workbook.sheets:
                raise ValueError(f"결과 시트를 찾을 수 없습니다: {sheet_name}")
            count = 0
            with workbook.get_sheet(sheet_name) as sheet:
                header_found = False
                for row in sheet.rows(sparse=False):
                    values = [item.v for item in row]
                    if text(cell(values, 0)) == "계열" and text(cell(values, 1)) == "대학교":
                        header_found = True
                        continue
                    if not header_found:
                        continue

                    track = text(cell(values, 0))
                    university = text(cell(values, 1))
                    department = text(cell(values, 2))
                    if not track or not university or not department:
                        continue

                    score = number(cell(values, 6))
                    reach = number(cell(values, 9))
                    target = number(cell(values, 10))
                    safety = number(cell(values, 11))
                    if None in (score, reach, target, safety):
                        continue

                    rows.append({
                        "track": track,
                        "university": university,
                        "department": department,
                        "status": text(cell(values, 3)),
                        "exam": number(cell(values, 4)),
                        "school": number(cell(values, 5)),
                        "score": score,
                        "percentile": number(cell(values, 7)),
                        "rank": text(cell(values, 8)),
                        "reach": reach,
                        "target": target,
                        "safety": safety,
                        "reachPct": number(cell(values, 12)),
                        "targetPct": number(cell(values, 13)),
                        "safetyPct": number(cell(values, 14)),
                    })
                    count += 1
                if not header_found:
                    raise ValueError(f"표 머리글을 찾을 수 없습니다: {sheet_name}")
            counts[sheet_name] = count

    auth_errors = sum(1 for row in rows if "인증오류" in row["status"])
    if auth_errors:
        raise ValueError(f"저장된 결과 중 {auth_errors}개 행이 제외(인증오류) 상태입니다. 인증 결과가 저장된 파일인지 확인해 주세요. 오류가 섞인 파일은 보관함에 저장하지 않습니다.")

    return {"ok": True, "sheets": counts, "rows": rows}


def main():
    try:
        if len(sys.argv) != 2 or not os.path.isfile(sys.argv[1]):
            raise ValueError("선택한 원본 파일을 찾을 수 없습니다.")
        result = read_workbook(sys.argv[1])
    except Exception as error:
        result = {"ok": False, "error": str(error)}
    # Escaping non-ASCII keeps the subprocess protocol independent of the
    # Windows console code page. Node decodes the JSON escapes after parsing.
    sys.stdout.write(json.dumps(result, ensure_ascii=True, separators=(",", ":")))


if __name__ == "__main__":
    main()
