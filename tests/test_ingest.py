# SPDX-License-Identifier: MIT
"""M2 匯入：CSV 編碼偵測、Excel 工作表、錯誤訊息。"""

import pytest

from zstatlab.ingest import IngestError, read_data


def test_csv_utf8_with_bom(tmp_path):
    f = tmp_path / "u8.csv"
    f.write_bytes("name,值\n甲,1\n乙,2\n".encode("utf-8-sig"))
    df, enc = read_data(f)
    assert enc == "utf-8-sig"
    assert list(df.columns) == ["name", "值"]
    assert len(df) == 2


def test_csv_big5_autodetected(tmp_path):
    f = tmp_path / "b5.csv"
    f.write_bytes("name,城市\n王小明,台北\n李小美,高雄\n".encode("big5"))
    df, enc = read_data(f)
    assert enc == "big5"
    assert df.iloc[0, 0] == "王小明"
    assert df.iloc[1, 1] == "高雄"


def test_csv_explicit_encoding_mismatch_raises(tmp_path):
    f = tmp_path / "b5.csv"
    f.write_bytes("城市\n台北\n".encode("big5"))
    with pytest.raises(IngestError, match="big5"):
        read_data(f, encoding="utf-8")


def test_csv_auto_fails_on_binary_garbage(tmp_path):
    f = tmp_path / "bad.csv"
    f.write_bytes(bytes([0xFF, 0xFE, 0x00, 0x81, 0x0A, 0xC0]))
    with pytest.raises(IngestError, match="編碼"):
        read_data(f)


def test_xlsx_reads_default_first_sheet(tmp_path):
    pd = pytest.importorskip("pandas")
    f = tmp_path / "book.xlsx"
    df_w = pd.DataFrame({"a": [1, 2], "b": ["x", "y"]})
    df_second = pd.DataFrame({"c": [9]})
    with pd.ExcelWriter(f, engine="openpyxl") as w:
        df_w.to_excel(w, sheet_name="資料", index=False)
        df_second.to_excel(w, sheet_name="備註", index=False)
    df, fmt = read_data(f)
    assert fmt == "xlsx"
    assert list(df.columns) == ["a", "b"]
    assert len(df) == 2


def test_xlsx_sheet_by_name_and_index(tmp_path):
    pd = pytest.importorskip("pandas")
    f = tmp_path / "book.xlsx"
    with pd.ExcelWriter(f, engine="openpyxl") as w:
        pd.DataFrame({"a": [1]}).to_excel(w, sheet_name="第一", index=False)
        pd.DataFrame({"c": [9]}).to_excel(w, sheet_name="第二", index=False)
    by_name, _ = read_data(f, sheet="第二")
    assert list(by_name.columns) == ["c"]
    by_idx, _ = read_data(f, sheet=1)
    assert list(by_idx.columns) == ["c"]


def test_xlsx_missing_sheet_message(tmp_path):
    pd = pytest.importorskip("pandas")
    f = tmp_path / "book.xlsx"
    pd.DataFrame({"a": [1]}).to_excel(f, index=False)
    with pytest.raises(IngestError, match="工作表"):
        read_data(f, sheet="不存在")


def test_sheet_with_csv_raises(tmp_path):
    f = tmp_path / "d.csv"
    f.write_text("a,b\n1,2\n", encoding="utf-8")
    with pytest.raises(IngestError, match="sheet 僅適用於 Excel"):
        read_data(f, sheet="S1")


def test_legacy_xls_rejected(tmp_path):
    f = tmp_path / "old.xls"
    f.write_bytes(b"not really xls")
    with pytest.raises(IngestError, match=".xls"):
        read_data(f)


def test_missing_file(tmp_path):
    with pytest.raises(IngestError, match="找不到資料檔"):
        read_data(tmp_path / "nope.csv")
