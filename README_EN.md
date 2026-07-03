# BodhiPDF

> [🇨🇳 中文](README.md#中文) | [🇺🇸 English](README.md#english)

## Introduction

**BodhiPDF** is a lightweight PDF reader designed to provide a clean, clear, convenient, and efficient reading experience. It helps users focus on the document itself rather than on complicated software operations.

**Bodhi** comes from Sanskrit and means “awakening” or “enlightenment,” symbolizing wisdom, awareness, and depth.

## Core Features

### Practical Annotation Tools

BodhiPDF provides four commonly used annotation tools: **Pen, Eraser, Highlighter, and Text Box**.

- **Pen**: used for freehand drawing. Users can customize color and line width. The pen supports stroke straightening: after drawing a curved stroke, pause at the endpoint for about **0.5 seconds** and the current stroke will automatically become a straight line. The pen also supports underline mode and geometry mode, including rectangles, triangles, circles/ellipses, arrows, and other common shapes.
- **Highlighter**: used for highlighting text or drawing translucent highlight strokes. Its workflow is similar to the pen and supports color, width, and opacity settings, making it useful for marking important paragraphs, formulas, or keywords.
- **Text Box**: used for typing notes directly on PDF pages. Text boxes support ordinary text input and simple TeX conversion. Users can wrap simple TeX code with `\[` and `\]`; after typing, double-tap the `Control` key to convert it into Unicode-style mathematical text.
- **Eraser**: used to remove annotations created by the pen, highlighter, and text box tools. It supports both continuous and discontinuous erasing modes, allowing users to delete an entire stroke or erase only a local portion.

### Page Jumping and Reading Memory

BodhiPDF displays the current page number in the lower-right corner. The page module supports direct page input and page jumping. After a jump or reading-position change, BodhiPDF remembers the previous position and shows it in the lower-left corner, allowing users to quickly return to where they were.

### Internal Link Preview

BodhiPDF supports previews for internal PDF links. When the cursor stays over an internal link for about **0.7 seconds**, a preview window appears and shows content near the link destination. Users can inspect the target before deciding whether to jump. This is especially useful for documents with frequent theorem, formula, footnote, citation, or table-of-contents navigation.

### Bookmarks and Favorites

BodhiPDF includes a left sidebar. Click the upper-left sidebar button to show or hide it. The sidebar has two sections:

- **Bookmarks**: displays the outline or table of contents provided by the PDF.
- **Favorites**: lets users save important pages, rename them, and return to them quickly later.

### Search

BodhiPDF supports full-text search. Users can type a keyword in the upper-right search box, and the results will appear in the right sidebar. Clicking a result jumps directly to the corresponding location in the PDF.

### Multi-Tab Reading

BodhiPDF supports multi-tab reading. Users can open multiple PDF files at the same time and switch freely between them from the top tab bar, making it easier to move between papers, textbooks, and reference materials.

## Acknowledgements

The design and development of BodhiPDF were informed by the experience of several excellent reading and annotation applications, especially **PDF Expert** and **Skim** on Mac, as well as **Notability** on Mac and iPad. We sincerely thank and deeply respect the developers, designers, and product teams behind these applications.

We also thank every person who uses BodhiPDF. Suggestions, issue reports, and real reading experiences are warmly welcome, and they will help BodhiPDF continue to improve in practical reading scenarios.

## Disclaimer

The software name, logo design, interface design ideas, and feature combination of BodhiPDF were independently designed and implemented by the original author. Any resemblance in name, visual elements, interaction patterns, or feature behavior to other software is purely coincidental.

This software is provided as is. Users are responsible for determining whether it is suitable for their own reading, annotation, and file-processing needs. The original author shall not be liable for any direct or indirect consequences arising from the use, inability to use, or misuse of this software. The final right of interpretation of the software and related materials belongs to the original author.

## Copyright Notice

Unless otherwise stated, the software name, logo, interface design, interaction patterns, feature concepts, design ideas, and related written materials of BodhiPDF are owned by the original author. Without the original author's explicit written permission, no individual or organization may copy, adapt, distribute, publish, display, imitate, incorporate into other software or product designs, or otherwise use these materials in any form, especially for commercial purposes.

The original author reserves the right to pursue legal responsibility for any unauthorized use, plagiarism, imitation, commercial exploitation, or other infringement of the author's rights and interests.
