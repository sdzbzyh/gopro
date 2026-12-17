#!/usr/bin/env python3
"""parse_doc.py - 提取旧版 .doc (Word 97-2003, UTF-16LE 文本流) 的段落文本
用法: parse_doc.py <file.doc> <out.txt> [commands_out.txt]
"""
import re, sys

def main():
    data = open(sys.argv[1], 'rb').read()
    # UTF-16LE 连续可打印字符 (含 CJK) 抽取
    text = data.decode('utf-16-le', 'ignore')
    paras = []
    cur = []
    for ch in text:
        if ch in '\r\n\x07':
            if cur:
                paras.append(''.join(cur))
                cur = []
        elif ch.isprintable() or ch == '\t':
            cur.append(ch)
        else:
            if cur:
                paras.append(''.join(cur))
                cur = []
    if cur:
        paras.append(''.join(cur))
    paras = [p for p in paras if p.strip()]
    open(sys.argv[2], 'w', encoding='utf-8').write('\n'.join(paras))
    print(f"{len(paras)} paragraphs -> {sys.argv[2]}")
    if len(sys.argv) > 3:
        cmds = [p for p in paras if re.search(r'(sf |tftp|bootm|mkfs|dd if=|ssh|telnet|setenv|opkg|mount )', p)]
        open(sys.argv[3], 'w', encoding='utf-8').write('\n'.join(cmds))
        print(f"{len(cmds)} command lines -> {sys.argv[3]}")

if __name__ == '__main__':
    main()
