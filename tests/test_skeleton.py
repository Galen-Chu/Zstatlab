# SPDX-License-Identifier: MIT
"""骨架煙霧測試：套件可匯入、版本存在（P1-01）。"""
import zstatlab


def test_package_imports():
    assert zstatlab.__version__ == "0.1.0"
