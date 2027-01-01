/// The style of the report page: the tokens of unified-design-system.
const String reportCss = '''

:root{--bg:#F6F4F3;--card:#FCFBFB;--line:#E0DAD7;--text:#211D1B;--muted:#5C504B;color-scheme:light dark}
@media (prefers-color-scheme:dark){:root{--bg:#211D1B;--card:#2B2624;--line:#463E3A;--text:#ECEAE9;
--muted:#C6C0BC}}
html{font-size:16px}@media (min-width:2400px){html{font-size:22px}}
body{margin:0;background:var(--bg);color:var(--text);font:1rem/1.5 system-ui,sans-serif}
main{max-width:100rem;margin:0 auto;padding:1.5rem 1rem 3rem;box-sizing:border-box}
h2{font-size:1.125rem;font-weight:600;margin:2rem 0 .75rem}
.card{background:var(--card);border:1px solid var(--line);border-radius:8px;padding:1rem}
.scroll{overflow-x:auto}
.legend{display:flex;gap:1.5rem;margin:0 0 .75rem}.legend span{display:flex;align-items:center;gap:.4rem}
.sw{width:.75rem;height:.75rem;border-radius:2px}
.chart{display:grid;grid-template-columns:max-content 1fr;gap:1rem .75rem;align-items:center}
.lab{color:var(--muted);text-align:right;font-size:.875rem}
.pair{display:grid;gap:2px;border-left:1px solid var(--line)}
.track{display:flex;align-items:center;gap:.4rem;font-size:.875rem;font-variant-numeric:tabular-nums}
.bar{height:1rem;border-radius:0 4px 4px 0}
table{border-collapse:collapse;font-variant-numeric:tabular-nums;white-space:nowrap}
th,td{padding:.375rem .75rem;border-bottom:1px solid var(--line);text-align:right}
th{color:var(--muted);font-weight:600}th:nth-child(-n+2),td:nth-child(-n+2){text-align:left}
tr:last-child td{border-bottom:0}
''';
