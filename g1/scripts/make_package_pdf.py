#!/usr/bin/env python3
"""Render docs/g1-5g/aurora-g1-5g-design-package.md to PDF. Needs: pip install markdown; node + playwright."""
import os
import subprocess
import sys
import markdown

D = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "docs", "g1-5g")
CSS = """
@page { size: A4; margin: 17mm 16mm 18mm; }
body { font: 9.6pt/1.45 'Inter','Helvetica Neue',Arial,sans-serif; color:#1b2230; margin:0 }
h1 { font-size:22pt; line-height:1.2; margin:0 0 6pt; letter-spacing:-.2pt }
h2 { font-size:15pt; margin:20pt 0 6pt; padding-top:8pt; border-top:1.2pt solid #1f5fa8; break-after:avoid }
h3 { font-size:11.2pt; margin:13pt 0 4pt; color:#1f5fa8; break-after:avoid }
p, li { orphans:3; widows:3 } p { margin:0 0 6pt }
table { border-collapse:collapse; width:100%; margin:5pt 0 9pt; font-size:8.7pt; line-height:1.35 }
th { text-align:left; background:#e9eff7; font-weight:600 }
th,td { padding:3.4pt 6pt; border-bottom:.6pt solid #cfd7e3; vertical-align:top }
tr { break-inside:avoid } thead { display:table-header-group }
pre { font:7pt/1.28 'DejaVu Sans Mono',monospace; background:#f5f7fa; padding:7pt; break-inside:avoid; margin:5pt 0 9pt }
code { font:8.4pt 'DejaVu Sans Mono',monospace } pre code { font:inherit }
img { width:100%; border-radius:3pt; break-inside:avoid } a { color:#1f5fa8; text-decoration:none }
"""
md = open(os.path.join(D, "aurora-g1-5g-design-package.md")).read()
html = "<!doctype html><meta charset=utf-8><title>Aurora G1-5G design package</title><style>%s</style>%s" % (
    CSS, markdown.markdown(md, extensions=["tables", "fenced_code", "sane_lists"]))
src = os.path.join(D, "_package.html")
open(src, "w").write(html)
out = os.path.abspath(sys.argv[1])
js = """const {chromium}=require('playwright');(async()=>{const b=await chromium.launch();const p=await b.newPage();
await p.goto('file://%s');await p.pdf({path:'%s',preferCSSPageSize:true,printBackground:true,displayHeaderFooter:true,
headerTemplate:'<span></span>',footerTemplate:'<div style="font:7.5px Arial;color:#667;width:100%%;padding:0 16mm;display:flex;justify-content:space-between"><span>Aurora G1-5G design package 1.0</span><span><span class=pageNumber></span> / <span class=totalPages></span></span></div>'});
await b.close()})()""" % (os.path.abspath(src), out)
subprocess.run(["node", "-e", js], check=True)
os.remove(src)
