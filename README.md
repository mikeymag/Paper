# BodhiPDF

> [🇨🇳 中文](#中文) | [🇺🇸 English](#english)

## 中文

### 简介

**BodhiPDF** 是一款轻量化 PDF 阅读器，旨在为用户提供简洁、清晰、便捷而高效的 PDF 阅读体验。让用户将注意力投入到阅读内容本身，而非复杂的软件操作中。

**Bodhi** 取自梵文，意为“菩提”，寓意智慧、觉醒与深刻。

### 核心功能

#### 实用的批注工具

BodhiPDF 提供四类常用批注工具：**笔、橡皮、荧光笔、文本框**。

- **笔**：用于自由绘制轨迹。用户可以自定义颜色和线宽。笔支持“以曲变直”：用户绘制曲线后，如果在落点处停顿约 **0.5 秒** 以上，当前轨迹会自动变成直线。笔还支持下划线模式和几何图形模式，可用于绘制矩形、三角形、圆/椭圆、箭头等常用形状。
- **荧光笔**：用于高亮文本或自由绘制半透明高亮轨迹。它的使用方式与笔类似，支持颜色、粗细和透明度等设置，适合标记重点段落、公式或关键词。
- **文本框**：用于在 PDF 页面上键入文本说明。文本框支持普通文字输入，也支持简单的 TeX 代码转换。用户可以用 `\[` 和 `\]` 作为定界符输入简单 TeX 内容，输入完成后双击 `Control` 键，即可将其转换为 Unicode 风格的数学公式。
- **橡皮**：用于清除笔、荧光笔和文本框等工具产生的批注内容。橡皮提供连续和不连续两种清除方式，可以删除整条轨迹，也可以只擦除局部区域。

#### 页码跳转与阅读记忆

BodhiPDF 会在右下角显示当前页码。页码模块支持直接输入页码并跳转到指定页面。发生跳转或阅读位置变化后，软件会记录上一次阅读位置，并在左下角显示记忆页码，方便用户快速返回之前的位置。

#### 超链接预览

BodhiPDF 支持 PDF 内部超链接预览。当鼠标停留在 PDF 内部链接上约 **0.7 秒** 后，软件会弹出一个预览窗口，显示该链接目标位置附近的内容。用户可以先快速查看目标内容，再决定是否跳转。对于需要频繁阅读定理、公式、脚注、引用或目录跳转的文档，这一功能可以显著减少来回翻页带来的中断。

#### 书签与收藏

BodhiPDF 支持左侧边栏。点击左上角的侧边栏按钮即可显示或隐藏侧边栏。侧边栏包含两个部分：

- **书签**：显示 PDF 自带的目录或大纲信息。
- **收藏**：用户可以把重要页面加入收藏，并自定义收藏名称，方便之后快速返回。

#### 搜索

BodhiPDF 支持全文搜索。用户可以在右上角搜索框中输入关键词，搜索结果会显示在右侧边栏中。点击搜索结果即可跳转到对应位置，帮助用户快速定位内容。

#### 多标签页

BodhiPDF 支持多标签页阅读。用户可以同时打开多个 PDF 文件，并在顶部标签栏中自由切换，从而在多篇文献、教材或资料之间快速移动。

### 致谢

BodhiPDF 的设计与功能开发参考并借鉴了多款优秀阅读与批注软件的经验，尤其包括 Mac 上的 **PDF Expert**、**Skim**，以及 Mac 和 iPad 上的 **Notability**。在此向这些软件的开发者、设计师和产品团队表示衷心的感谢与崇高的敬意。

也感谢每一位使用 BodhiPDF 的用户。欢迎大家提出宝贵意见、反馈问题、分享使用体验，让 BodhiPDF 在真实阅读场景中继续改进。

### 免责声明

BodhiPDF 的软件名称、图标设计、界面设计思路与功能组合均由原作者独立设计和实现。如有任何名称、视觉元素、交互方式或功能表现与其他软件存在相似之处，均属巧合。

本软件按现状提供。用户应自行判断其是否适合自己的阅读、批注和文件处理需求。因使用、无法使用或误用本软件而导致的任何直接或间接后果，原作者不承担责任。软件相关内容的最终解释权归原作者所有。

### 版权声明

BodhiPDF 的软件名称、图标、界面设计、交互方式、功能构想、设计理念以及相关文字说明等内容，除特别注明外，均归原作者所有。未经原作者明确书面许可，任何个人或组织不得以复制、改编、分发、发布、展示、反向仿制、用于其他软件或产品设计等任何形式使用上述内容，更不得将其用于商业用途。

对于未经授权使用、抄袭、仿制、商用或其他侵犯原作者权益的行为，原作者保留依法追究责任的权利。

---

## English

### Introduction

**BodhiPDF** is a lightweight PDF reader designed to provide a clean, clear, convenient, and efficient reading experience. It helps users focus on the document itself rather than on complicated software operations.

**Bodhi** comes from Sanskrit and means “awakening” or “enlightenment,” symbolizing wisdom, awareness, and depth.

### Core Features

#### Practical Annotation Tools

BodhiPDF provides four commonly used annotation tools: **Pen, Eraser, Highlighter, and Text Box**.

- **Pen**: used for freehand drawing. Users can customize color and line width. The pen supports stroke straightening: after drawing a curved stroke, pause at the endpoint for about **0.5 seconds** and the current stroke will automatically become a straight line. The pen also supports underline mode and geometry mode, including rectangles, triangles, circles/ellipses, arrows, and other common shapes.
- **Highlighter**: used for highlighting text or drawing translucent highlight strokes. Its workflow is similar to the pen and supports color, width, and opacity settings, making it useful for marking important paragraphs, formulas, or keywords.
- **Text Box**: used for typing notes directly on PDF pages. Text boxes support ordinary text input and simple TeX conversion. Users can wrap simple TeX code with `\[` and `\]`; after typing, double-tap the `Control` key to convert it into Unicode-style mathematical text.
- **Eraser**: used to remove annotations created by the pen, highlighter, and text box tools. It supports both continuous and discontinuous erasing modes, allowing users to delete an entire stroke or erase only a local portion.

#### Page Jumping and Reading Memory

BodhiPDF displays the current page number in the lower-right corner. The page module supports direct page input and page jumping. After a jump or reading-position change, BodhiPDF remembers the previous position and shows it in the lower-left corner, allowing users to quickly return to where they were.

#### Internal Link Preview

BodhiPDF supports previews for internal PDF links. When the cursor stays over an internal link for about **0.7 seconds**, a preview window appears and shows content near the link destination. Users can inspect the target before deciding whether to jump. This is especially useful for documents with frequent theorem, formula, footnote, citation, or table-of-contents navigation.

#### Bookmarks and Favorites

BodhiPDF includes a left sidebar. Click the upper-left sidebar button to show or hide it. The sidebar has two sections:

- **Bookmarks**: displays the outline or table of contents provided by the PDF.
- **Favorites**: lets users save important pages, rename them, and return to them quickly later.

#### Search

BodhiPDF supports full-text search. Users can type a keyword in the upper-right search box, and the results will appear in the right sidebar. Clicking a result jumps directly to the corresponding location in the PDF.

#### Multi-Tab Reading

BodhiPDF supports multi-tab reading. Users can open multiple PDF files at the same time and switch freely between them from the top tab bar, making it easier to move between papers, textbooks, and reference materials.

### Acknowledgements

The design and development of BodhiPDF were informed by the experience of several excellent reading and annotation applications, especially **PDF Expert** and **Skim** on Mac, as well as **Notability** on Mac and iPad. We sincerely thank and deeply respect the developers, designers, and product teams behind these applications.

We also thank every person who uses BodhiPDF. Suggestions, issue reports, and real reading experiences are warmly welcome, and they will help BodhiPDF continue to improve in practical reading scenarios.

### Disclaimer

The software name, logo design, interface design ideas, and feature combination of BodhiPDF were independently designed and implemented by the original author. Any resemblance in name, visual elements, interaction patterns, or feature behavior to other software is purely coincidental.

This software is provided as is. Users are responsible for determining whether it is suitable for their own reading, annotation, and file-processing needs. The original author shall not be liable for any direct or indirect consequences arising from the use, inability to use, or misuse of this software. The final right of interpretation of the software and related materials belongs to the original author.

### Copyright Notice

Unless otherwise stated, the software name, logo, interface design, interaction patterns, feature concepts, design ideas, and related written materials of BodhiPDF are owned by the original author. Without the original author's explicit written permission, no individual or organization may copy, adapt, distribute, publish, display, imitate, incorporate into other software or product designs, or otherwise use these materials in any form, especially for commercial purposes.

The original author reserves the right to pursue legal responsibility for any unauthorized use, plagiarism, imitation, commercial exploitation, or other infringement of the author's rights and interests.
