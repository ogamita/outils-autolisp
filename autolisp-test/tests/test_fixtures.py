#!/usr/bin/env python3
"""Vérifie le cycle de vie sur le framework et le runner partagé."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
ENGINE = os.environ.get('CLAUTOLISP_TEST_BIN') or shutil.which('clautolisp') or 'clautolisp'


class Fixtures(unittest.TestCase):
    def test_phases_and_failures(self):
        for module in ('test-framework', 'test-runner'):
            for scenario, expected, order in (
                ('success', 'ok', 'setup body teardown'),
                ('setup-error', 'error', 'setup teardown'),
                ('assertion', 'fail', 'setup body teardown'),
                ('runtime-error', 'error', 'setup body teardown'),
                ('teardown-error', 'error', 'setup body teardown'),
                ('double-error', 'error', 'setup body teardown'),
            ):
                with self.subTest(module=module, scenario=scenario), tempfile.TemporaryDirectory() as tmp:
                    setup = '(car 42)' if scenario == 'setup-error' else 'T'
                    body = '(is nil "primary-assertion")' if scenario in ('assertion', 'double-error') else '(car 42)' if scenario == 'runtime-error' else 'T'
                    teardown = '(car 42)' if scenario in ('teardown-error', 'double-error') else 'T'
                    expression = f'''(progn
                      (setq events nil)
                      (defsuite "fixtures") (in-suite "fixtures")
                      (deftest-fixture "case"
                        '(lambda () (setq events (append events '(setup))) {setup})
                        '(lambda () (setq events (append events '(body))) {body})
                        '(lambda () (setq events (append events '(teardown))) {teardown}))
                      (setq result (t:run-test "fixtures" (cadr (assoc "fixtures" *t:suites*))))
                      (princ "RESULT=") (prin1 result)
                      (princ " EVENTS=") (prin1 events) (terpri))'''
                    result = subprocess.run([ENGINE, '-norc', '--host', 'cador', '--dialect', 'bricscad-v26',
                        '-x', f'(setq *tu:repo-dir* "{tmp}" *outils-autolisp-root* "{ROOT.as_posix()}")',
                        '-l', str(ROOT / f'autolisp-test/{module}.lsp'), '-x', expression, '-x', '(quit)'],
                        text=True, capture_output=True, timeout=30)
                    output = result.stdout.upper()
                    self.assertRegex(output, rf'RESULT=\(:?{expected.upper()} ', result.stdout + result.stderr)
                    self.assertIn(f'EVENTS=({order.upper()})', output)
                    if scenario == 'double-error':
                        self.assertIn('PRIMARY-ASSERTION', output)
                        self.assertIn('TEARDOWN:', output)

    def test_native_contract_probe(self):
        with tempfile.TemporaryDirectory() as tmp:
            result = subprocess.run([ENGINE, '-norc', '--host', 'cador', '--dialect', 'bricscad-v26',
                '-x', f'(setq *tu:repo-dir* "{tmp}" *outils-autolisp-root* "{ROOT.as_posix()}")',
                '-l', str(ROOT / 'autolisp-test/test-runner.lsp'),
                '-l', str(ROOT / 'autolisp-test/tests/test-fixtures.lsp'),
                '-x', '(if (tu:verify-fixture-lifecycle) (princ "FIXTURE-CONTRACT-OK"))', '-x', '(quit)'],
                capture_output=True, text=True, timeout=30)
            self.assertIn('FIXTURE-CONTRACT-OK', result.stdout, result.stderr)

    def test_named_fixture_reports_error_and_runs_teardown(self):
        import xml.etree.ElementTree as ET
        with tempfile.TemporaryDirectory() as tmp:
            report = Path(tmp) / 'junit.xml'
            args = [ENGINE, '-norc', '--host', 'cador', '--dialect', 'bricscad-v26',
                '-x', f'(setq *tu:repo-dir* "{tmp}" *outils-autolisp-root* "{ROOT.as_posix()}")',
                '-l', str(ROOT / 'autolisp-test/test-runner.lsp'),
                '-x', f'(setenv "AUTOLISP_TEST_JUNIT" "{report.as_posix()}")',
                '-x', """(progn (defsuite "fixture") (in-suite "fixture")
                  (deftest-fixture "named" '(lambda () T)
                    '(lambda () (car 42)) '(lambda () (princ "TEARDOWN-RAN")))
                  (C:RUN-NAMED "fixture" "named") (C:WRITE-SUMMARY))""", '-x', '(quit)']
            result = subprocess.run(args, text=True, capture_output=True, timeout=30)
            self.assertIn('TEARDOWN-RAN', result.stdout)
            cases = list(ET.parse(report).iter('testcase'))
            self.assertEqual(len(cases), 1)
            self.assertIsNotNone(cases[0].find('error'))


if __name__ == '__main__':
    unittest.main()
