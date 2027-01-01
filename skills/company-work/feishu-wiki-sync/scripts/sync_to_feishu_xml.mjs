#!/usr/bin/env node
/**
 * sync_to_feishu_xml.mjs
 * Generalized Markdown-bundle -> Native Feishu XML sync engine via lark-cli.
 *
 * Manifest JSON schema:
 * {
 *   "docs": [
 *     {
 *       "file": "README.md",
 *       "title": "专题总览",
 *       "obj_token": "doxcn...",
 *       "url": "https://xxx.feishu.cn/wiki/...",
 *       "isRoot": true,
 *       "attachFile": "optional_attachment.html"
 *     }
 *   ],
 *   "extraLinks": { "optional_attachment.html": "https://xxx.feishu.cn/wiki/..." },
 *   "cleanTitles": { "README.md": "《专题总览》" },
 *   "imageOwnerDoc": { "img.png": "https://xxx.feishu.cn/wiki/..." }
 * }
 */

import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { spawnSync } from "node:child_process";

const ENV = {
  ...process.env,
  LARKSUITE_CLI_NO_UPDATE_NOTIFIER: "1",
  LARKSUITE_CLI_NO_SKILLS_NOTIFIER: "1",
};

function parseArgs(argv) {
  const out = { dryRun: false, only: null, dir: null, manifest: null, help: false };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === "--help" || a === "-h") out.help = true;
    else if (a === "--dry-run") out.dryRun = true;
    else if (a === "--dir") out.dir = argv[++i];
    else if (a === "--manifest") out.manifest = argv[++i];
    else if (a === "--only") out.only = argv[++i];
  }
  return out;
}

function resolveLarkScript() {
  const candidates = [
    process.env.LARK_CLI_SCRIPT,
    path.join(process.env.APPDATA || path.join(os.homedir(), "AppData", "Roaming"), "npm/node_modules/@larksuite/cli/scripts/run.js"),
    "/usr/local/lib/node_modules/@larksuite/cli/scripts/run.js",
  ].filter(Boolean);
  for (const c of candidates) {
    if (fs.existsSync(c)) return c;
  }
  return null;
}

function runLark(args, cwd, stdinText = undefined) {
  const larkScript = resolveLarkScript();
  const cmd = larkScript ? process.execPath : "lark-cli";
  const finalArgs = larkScript ? [larkScript, ...args] : args;
  const res = spawnSync(cmd, finalArgs, {
    cwd,
    env: ENV,
    encoding: "utf8",
    input: stdinText,
    shell: false,
  });
  if (res.error) throw res.error;
  const stdout = (res.stdout || "").trim();
  const stderr = (res.stderr || "").trim();
  const firstBrace = stdout.indexOf("{");
  const parsed = firstBrace >= 0 ? JSON.parse(stdout.slice(firstBrace)) : null;
  if (res.status !== 0 || !parsed?.ok) {
    throw new Error(
      `lark-cli failed (${res.status}): args=${JSON.stringify(args)}\nSTDOUT:\n${stdout.slice(0, 700)}\nSTDERR:\n${stderr.slice(0, 700)}`
    );
  }
  return parsed.data;
}

function getWebpSize(filePath) {
  const buf = fs.readFileSync(filePath);
  const chunk = buf.toString("ascii", 12, 16);
  if (chunk === "VP8X") {
    return {
      width: 1 + (buf[24] | (buf[25] << 8) | (buf[26] << 16)),
      height: 1 + (buf[27] | (buf[28] << 8) | (buf[29] << 16)),
    };
  }
  if (chunk === "VP8 ") {
    return {
      width: buf.readUInt16LE(26) & 0x3fff,
      height: buf.readUInt16LE(28) & 0x3fff,
    };
  }
  if (chunk === "VP8L") {
    const bits = buf.readUInt32LE(21);
    return {
      width: (bits & 0x3fff) + 1,
      height: ((bits >> 14) & 0x3fff) + 1,
    };
  }
  return { width: 900, height: 506 };
}

function escXml(s) {
  return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
}

function escText(s) {
  return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}

function renderCodeSpan(raw) {
  const s = raw.trim();
  if (/^Alpha$/i.test(s)) return `<span text-color="red"><b>Alpha</b></span>`;
  if (/^Beta$/i.test(s)) return `<span text-color="orange"><b>Beta</b></span>`;
  if (/^正式版$/.test(s)) return `<span text-color="green"><b>正式版</b></span>`;

  const isTrueCode =
    /^(GET|POST|PUT|DELETE)\s+\//i.test(s) ||
    /^[a-z0-9_.-]+\.(com|io|cn|html|md|json|png|jpg|webp)(\/[^\s]*)?$/i.test(s) ||
    /^[A-Z]{2,}-[A-Z0-9-]+$/.test(s) ||
    /^[a-z]+_[a-z0-9_]+$/.test(s) ||
    /^[a-z0-9-]+\/[a-z0-9-*._]+$/i.test(s) ||
    /^(\/[a-z0-9-]+|ego-browser|lark-cli|@[A-Za-z0-9_]+)$/i.test(s) ||
    s.includes("[*]");

  return isTrueCode ? `<code>${escText(s)}</code>` : escText(s);
}

function createConverter(kbDir, manifest) {
  const urlMap = { ...(manifest.extraLinks || {}) };
  const cleanTitleMap = { ...(manifest.cleanTitles || {}) };
  const imageOwnerDoc = { ...(manifest.imageOwnerDoc || {}) };

  for (const d of manifest.docs || []) {
    if (d.file && d.url) urlMap[d.file] = d.url;
    if (d.file && d.title && !cleanTitleMap[d.file]) {
      cleanTitleMap[d.file] = `《${d.title}》`;
    }
  }
  if (manifest.prototypeWikiNode?.url && manifest.prototypeUpload?.file_name) {
    urlMap[manifest.prototypeUpload.file_name] = manifest.prototypeWikiNode.url;
  }

  function renderLink(rawLabel, rawHref, isBold) {
    let href = rawHref;
    let label = rawLabel.replace(/\*\*/g, "").replace(/`/g, "").trim();

    if (href.startsWith("file:///") || (!href.startsWith("http://") && !href.startsWith("https://") && !href.startsWith("#"))) {
      const base = path.basename(decodeURIComponent(href.split("#")[0]));
      if (urlMap[base]) {
        href = urlMap[base];
        if (label.endsWith(".md") || label.endsWith(".html")) {
          label = cleanTitleMap[base] || label.replace(/\.(md|html)$/, "");
        }
      } else if (imageOwnerDoc[base]) {
        href = imageOwnerDoc[base];
      } else {
        return isBold ? `<b>${escText(label)}</b>` : escText(label);
      }
    } else if (href.startsWith("#")) {
      return isBold ? `<b>${escText(label)}</b>` : escText(label);
    }

    const inner = isBold ? `<b>${escText(label)}</b>` : escText(label);
    return `<a href="${escXml(href)}">${inner}</a>`;
  }

  function inlineToXml(text) {
    if (!text) return "";
    const s = text.replace(/\\\$/g, "$");
    const tokens = [];
    let i = 0;
    while (i < s.length) {
      if (s[i] === "[") {
        const closeBracket = s.indexOf("]", i + 1);
        if (closeBracket > i && s[closeBracket + 1] === "(") {
          let depth = 1;
          let j = closeBracket + 2;
          while (j < s.length && depth > 0) {
            if (s[j] === "(") depth++;
            else if (s[j] === ")") depth--;
            j++;
          }
          if (depth === 0) {
            tokens.push({ type: "link", label: s.slice(i + 1, closeBracket), href: s.slice(closeBracket + 2, j - 1).trim() });
            i = j;
            continue;
          }
        }
      }
      if (s[i] === "`") {
        const end = s.indexOf("`", i + 1);
        if (end > i) {
          tokens.push({ type: "code", text: s.slice(i + 1, end) });
          i = end + 1;
          continue;
        }
      }
      if (s.startsWith("**", i)) {
        const end = s.indexOf("**", i + 2);
        if (end > i + 2) {
          tokens.push({ type: "bold", text: s.slice(i + 2, end) });
          i = end + 2;
          continue;
        }
      }
      if (s[i] === "*" && s[i + 1] !== " " && s[i + 1] !== "*") {
        const end = s.indexOf("*", i + 1);
        if (end > i + 1 && s[end - 1] !== " ") {
          tokens.push({ type: "italic", text: s.slice(i + 1, end) });
          i = end + 1;
          continue;
        }
      }
      if (s.startsWith("https://", i) || s.startsWith("http://", i)) {
        const m = s.slice(i).match(/^https?:\/\/[^\s)）\]>，。；、]+/);
        if (m) {
          tokens.push({ type: "url", url: m[0] });
          i += m[0].length;
          continue;
        }
      }
      if (tokens.length > 0 && tokens[tokens.length - 1].type === "text") {
        tokens[tokens.length - 1].text += s[i];
      } else {
        tokens.push({ type: "text", text: s[i] });
      }
      i++;
    }

    return tokens
      .map((t) => {
        if (t.type === "text") return escText(t.text);
        if (t.type === "code") return renderCodeSpan(t.text);
        if (t.type === "bold") {
          const mLink = t.text.match(/^\[([^\]]+)\]\(([^)]+)\)$/);
          if (mLink) return renderLink(mLink[1], mLink[2], true);
          const inner = inlineToXml(t.text);
          if (inner.includes("<a ")) return inner;
          return `<b>${inner.replace(/<\/?b>/g, "")}</b>`;
        }
        if (t.type === "italic") {
          const inner = inlineToXml(t.text);
          if (inner.includes("<a ")) return inner;
          return `<em>${inner.replace(/<\/?em>/g, "")}</em>`;
        }
        if (t.type === "link") return renderLink(t.label, t.href, false);
        if (t.type === "url") return `<a href="${escXml(t.url)}">${escText(t.url)}</a>`;
        return "";
      })
      .join("");
  }

  function splitTableRow(line) {
    let s = line.trim();
    if (s.startsWith("|")) s = s.slice(1);
    if (s.endsWith("|")) s = s.slice(0, -1);
    const cells = [];
    let cur = "";
    for (let i = 0; i < s.length; i++) {
      if (s[i] === "\\" && s[i + 1] === "|") {
        cur += "|";
        i++;
      } else if (s[i] === "|") {
        cells.push(cur.trim());
        cur = "";
      } else {
        cur += s[i];
      }
    }
    cells.push(cur.trim());
    return cells;
  }

  function visualLen(mdStr) {
    const plain = mdStr.replace(/<br\s*\/?>/gi, "\n").replace(/\[([^\]]+)\]\([^)]+\)/g, "$1").replace(/[*`]/g, "");
    let maxW = 0;
    for (const l of plain.split("\n")) {
      let w = 0;
      for (const ch of l) w += ch.charCodeAt(0) > 127 ? 1.8 : 1;
      if (w > maxW) maxW = w;
    }
    return maxW;
  }

  function buildTableXml(tableLines) {
    const headerCells = splitTableRow(tableLines[0]);
    const colCount = headerCells.length;
    const bodyRows = tableLines.slice(2).map((l) => {
      const c = splitTableRow(l);
      while (c.length < colCount) c.push("");
      return c.slice(0, colCount);
    });

    const scores = Array(colCount).fill(0);
    for (let c = 0; c < colCount; c++) {
      const hLen = visualLen(headerCells[c]);
      const avgLen = bodyRows.reduce((acc, r) => acc + Math.min(visualLen(r[c]), 85), 0) / Math.max(1, bodyRows.length);
      scores[c] = Math.max(hLen * 1.15, avgLen, 5);
    }
    const weights = scores.map((sc) => Math.pow(sc, 0.72));
    const totalW = weights.reduce((a, b) => a + b, 0);
    const targetTotal = colCount >= 5 ? 900 : 820;
    const widths = weights.map((w) => Math.max(76, Math.min(460, Math.round((w / totalW) * targetTotal))));

    const colgroup = `<colgroup>${widths.map((w) => `<col width="${w}"/>`).join("")}</colgroup>`;
    const thead = `<thead><tr>${headerCells
      .map((c) => {
        const parts = c.replace(/\*\*/g, "").split(/<br\s*\/?>/gi).map((p) => p.trim()).filter(Boolean);
        if (parts.length === 0) return `<th background-color="light-gray" vertical-align="middle"><p></p></th>`;
        return `<th background-color="light-gray" vertical-align="middle">${parts.map((p) => `<p><b>${inlineToXml(p)}</b></p>`).join("")}</th>`;
      })
      .join("")}</tr></thead>`;
    const tbody = `<tbody>${bodyRows
      .map(
        (row) =>
          `<tr>${row
            .map((cell) => {
              const parts = cell.split(/<br\s*\/?>/gi).map((p) => p.trim()).filter(Boolean);
              if (parts.length === 0) return `<td vertical-align="top"><p></p></td>`;
              return `<td vertical-align="top">${parts.map((p) => `<p>${inlineToXml(p)}</p>`).join("")}</td>`;
            })
            .join("")}</tr>`
      )
      .join("")}</tbody>`;
    return `<table>${colgroup}${thead}${tbody}</table>`;
  }

  function buildListXml(listLines) {
    const items = listLines.map((line) => {
      const m = line.match(/^(\s*)(?:([-*+])|(\d+)\.)\s+(.*)$/);
      return {
        indent: m[1].replace(/\t/g, "  ").length,
        ordered: Boolean(m[3]),
        text: m[4].trim(),
      };
    });
    function renderSlice(startIdx, minIndent) {
      const ordered = items[startIdx].ordered;
      const tag = ordered ? "ol" : "ul";
      let html = `<${tag}>`;
      let idx = startIdx;
      while (idx < items.length) {
        const it = items[idx];
        if (it.indent < minIndent || it.indent > minIndent || it.ordered !== ordered) break;
        const liAttr = ordered ? ` seq="auto"` : "";
        let inner = inlineToXml(it.text);
        idx++;
        while (idx < items.length && items[idx].indent > minIndent) {
          const sub = renderSlice(idx, items[idx].indent);
          inner += sub.html;
          idx = sub.nextIdx;
        }
        html += `<li${liAttr}>${inner}</li>`;
      }
      html += `</${tag}>`;
      return { html, nextIdx: idx };
    }
    let out = "";
    let idx = 0;
    while (idx < items.length) {
      const r = renderSlice(idx, items[idx].indent);
      out += r.html;
      idx = r.nextIdx;
    }
    return out;
  }

  function markdownToXml(rawMd, docSpec) {
    let md = rawMd.replace(/\r\n/g, "\n").replace(/^# .+\n+/, "");
    if (docSpec.isRoot) md = md.replace(/^> \*\*归档目录\*\*：.+\n/gm, "");

    const lines = md.split("\n");
    const blocks = [`<title>${escText(docSpec.title)}</title>`];
    const images = [];
    let imgIdx = 0;
    let calloutUsed = 0;
    let i = 0;

    while (i < lines.length) {
      const line = lines[i];
      const trimmed = line.trim();
      if (!trimmed || /^---+$/.test(trimmed)) {
        i++;
        continue;
      }
      if (trimmed.startsWith("```")) {
        const lang = trimmed.slice(3).trim().toLowerCase();
        const codeLines = [];
        i++;
        while (i < lines.length && !lines[i].trim().startsWith("```")) {
          codeLines.push(lines[i]);
          i++;
        }
        i++;
        const body = codeLines.join("\n").trim();
        blocks.push(
          lang === "mermaid"
            ? `<whiteboard type="mermaid">${escText(body)}</whiteboard>`
            : `<pre lang="${escXml(lang || "plaintext")}"><code>${escText(body)}</code></pre>`
        );
        continue;
      }
      const imgMatch = trimmed.match(/^!\[([^\]]*)\]\(([^)]+)\)$/);
      if (imgMatch) {
        let relPath = null;
        const rawHref = imgMatch[2].trim();
        if (rawHref.startsWith("images/")) relPath = rawHref;
        else if (rawHref.startsWith("./images/")) relPath = rawHref.slice(2);
        else if (rawHref.startsWith("file:///") && rawHref.includes("/images/")) {
          relPath = "images/" + path.basename(decodeURIComponent(rawHref));
        }
        if (relPath && fs.existsSync(path.join(kbDir, relPath))) {
          imgIdx++;
          const slot = `FEISHU_IMG_SLOT_${imgIdx}`;
          images.push({ idx: imgIdx, relPath, caption: (imgMatch[1] || path.basename(relPath)).trim(), slot });
          blocks.push(`<p>${slot}</p>`);
          i++;
          continue;
        }
      }
      const hMatch = trimmed.match(/^(#{2,5})\s+(.*)$/);
      if (hMatch) {
        const level = hMatch[1].length;
        const hText = hMatch[2].trim();
        blocks.push(`<h${level}>${inlineToXml(hText)}</h${level}>`);
        if (docSpec.isRoot && (hText.includes("文件地图") || hText.includes("目录"))) {
          blocks.push(`<sub-page-list></sub-page-list>`);
        }
        i++;
        continue;
      }
      if (trimmed.startsWith(">")) {
        const qLines = [];
        while (i < lines.length && lines[i].trim().startsWith(">")) {
          qLines.push(lines[i].trim().replace(/^>\s?/, ""));
          i++;
        }
        let isAlert = false;
        let alertType = "info";
        if (qLines[0] && /^\[!(IMPORTANT|TIP|NOTE|WARNING|CAUTION)\]$/i.test(qLines[0].trim())) {
          const kind = qLines[0].trim().slice(2, -1).toUpperCase();
          qLines.shift();
          isAlert = true;
          if (kind === "WARNING" || kind === "CAUTION") alertType = "warn";
        }
        const isTopSummary = blocks.length <= 2;
        const useCallout = (isAlert || isTopSummary) && calloutUsed < 2;
        const innerParts = [];
        let qi = 0;
        while (qi < qLines.length) {
          const ql = qLines[qi].trim();
          if (!ql) { qi++; continue; }
          if (/^([-*+]|\d+\.)\s+/.test(ql)) {
            const subList = [];
            while (qi < qLines.length && /^\s*([-*+]|\d+\.)\s+/.test(qLines[qi])) {
              subList.push(qLines[qi]);
              qi++;
            }
            innerParts.push(buildListXml(subList));
          } else {
            innerParts.push(`<p>${inlineToXml(ql)}</p>`);
            qi++;
          }
        }
        if (useCallout) {
          calloutUsed++;
          const style =
            alertType === "warn"
              ? `emoji="⚠️" background-color="light-yellow" border-color="yellow"`
              : isTopSummary && !isAlert
                ? `emoji="📌" background-color="light-blue" border-color="blue"`
                : `emoji="💡" background-color="light-blue" border-color="blue"`;
          blocks.push(`<callout ${style}>${innerParts.join("")}</callout>`);
        } else {
          blocks.push(`<blockquote>${innerParts.join("")}</blockquote>`);
        }
        continue;
      }
      if (trimmed.startsWith("|") && i + 1 < lines.length && /^\s*\|[\s:|-]+\|\s*$/.test(lines[i + 1])) {
        const tLines = [];
        while (i < lines.length && lines[i].trim().startsWith("|")) {
          tLines.push(lines[i]);
          i++;
        }
        blocks.push(buildTableXml(tLines));
        continue;
      }
      if (/^\s*([-*+]|\d+\.)\s+/.test(line)) {
        const lLines = [];
        while (i < lines.length && /^\s*([-*+]|\d+\.)\s+/.test(lines[i])) {
          lLines.push(lines[i]);
          i++;
        }
        blocks.push(buildListXml(lLines));
        continue;
      }
      const pLines = [];
      while (
        i < lines.length &&
        lines[i].trim() &&
        !/^---+$/.test(lines[i].trim()) &&
        !lines[i].trim().startsWith("#") &&
        !lines[i].trim().startsWith(">") &&
        !lines[i].trim().startsWith("|") &&
        !lines[i].trim().startsWith("```") &&
        !/^!\[[^\]]*\]\([^)]+\)$/.test(lines[i].trim()) &&
        !/^\s*([-*+]|\d+\.)\s+/.test(lines[i])
      ) {
        pLines.push(lines[i].trim());
        i++;
      }
      if (pLines.length > 0) blocks.push(`<p>${pLines.map((l) => inlineToXml(l)).join("<br/>")}</p>`);
    }

    return { xml: blocks.join("\n"), images };
  }

  return { markdownToXml };
}

function main() {
  const args = parseArgs(process.argv.slice(2));
  if (args.help || !args.dir || !args.manifest) {
    console.log(
      "Usage: node sync_to_feishu_xml.mjs --dir <local_kb_dir> --manifest <manifest.json> [--only <file.md>] [--dry-run]"
    );
    process.exit(args.help ? 0 : 1);
  }

  const kbDir = path.resolve(args.dir);
  const manifest = JSON.parse(fs.readFileSync(path.resolve(args.manifest), "utf8"));
  const { markdownToXml } = createConverter(kbDir, manifest);
  const docs = (manifest.docs || []).filter((d) => !args.only || d.file === args.only);
  const results = [];

  for (const doc of docs) {
    const rawMd = fs.readFileSync(path.join(kbDir, doc.file), "utf8");
    const { xml, images } = markdownToXml(rawMd, doc);
    const fileLinks = (xml.match(/file:\/\/\//g) || []).length;
    const escapedBrTags = (xml.match(/&lt;br\s*\/?&gt;/gi) || []).length;
    const adjacentTables = (xml.match(/<\/table>\s*<table>/gi) || []).length;

    if (args.dryRun) {
      results.push({ file: doc.file, chars: xml.length, images: images.length, fileLinks, escapedBrTags, adjacentTables, dryRun: true });
      continue;
    }

    const upd = runLark(
      ["docs", "+update", "--doc", doc.obj_token, "--command", "overwrite", "--doc-format", "xml", "--content", "-", "--as", "user"],
      kbDir,
      xml
    );

    for (const img of images) {
      const mArgs = [
        "docs",
        "+media-insert",
        "--doc",
        doc.obj_token,
        "--file",
        img.relPath,
        "--align",
        "center",
        "--caption",
        img.caption,
        "--selection-with-ellipsis",
        img.slot,
        "--as",
        "user",
      ];
      if (img.relPath.toLowerCase().endsWith(".webp")) {
        const sz = getWebpSize(path.join(kbDir, img.relPath));
        const targetW = Math.min(900, sz.width);
        const targetH = Math.round((targetW * sz.height) / sz.width);
        mArgs.push("--width", String(targetW), "--height", String(targetH));
      }
      runLark(mArgs, kbDir);
    }

    if (images.length > 0) {
      const fetched = runLark(["docs", "+fetch", "--doc", doc.obj_token, "--detail", "with-ids", "--as", "user"], kbDir);
      const content = fetched.document?.content || "";
      const slotIds = [...content.matchAll(/<p[^>]*\bid="([^"]+)"[^>]*>FEISHU_IMG_SLOT_\d+<\/p>/g)].map((m) => m[1]);
      if (slotIds.length > 0) {
        runLark(["docs", "+update", "--doc", doc.obj_token, "--command", "block_delete", "--block-id", slotIds.join(","), "--as", "user"], kbDir);
      }
    }

    if (doc.attachFile && fs.existsSync(path.join(kbDir, doc.attachFile))) {
      runLark(
        ["docs", "+media-insert", "--doc", doc.obj_token, "--type", "file", "--file-view", "card", "--file", doc.attachFile, "--as", "user"],
        kbDir
      );
    }

    results.push({
      file: doc.file,
      url: doc.url,
      revision: upd.document?.revision_id,
      warnings: upd.warnings || [],
      imagesInserted: images.length,
    });
  }

  console.log(JSON.stringify(results, null, 2));
}

main();
