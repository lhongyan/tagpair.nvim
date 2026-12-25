# tagpair.nvim

纯 Lua、零外部依赖的 XML 成对标签重命名插件：改开始标签或闭合标签中的一端，另一端自动同步。

## 为什么不用 nvim-ts-autotag 的 XML rename？

`nvim-ts-autotag` 在 HTML/JSX 上表现很好，但在 XML 上失效：tree-sitter-xml 在你把 `<modelVersion>` 改成 `<artifactId>` 而闭合标签还没改的瞬间，会把这块区域解析成 `ERROR` 节点，闭合部分退化成散落的 `"</"`、`Name`、`">"` 节点，基于语法树节点查找的配对随之失败。

`tagpair.nvim` 不依赖 Treesitter，改用文本标签扫描 + 栈配对：先把注释、CDATA、处理指令等长掩码（保留换行与字节偏移），再扫描完整标签并按嵌套位置用栈（LIFO）配对，因此**在两端标签名暂时不匹配的状态下也能准确配对**。

## 功能

- **Esc 自动同步**：插入模式改完标签名按 `Esc`（`InsertLeave`）时，只要光标位于标签名内，就把该标签名同步到配对的另一端；修改普通正文或属性值后退出插入模式不会触发。
- **手动重命名**：默认在 XML buffer 内绑定 buffer 局部快捷键 `grn`，弹出 `vim.ui.input` 预填当前标签名，输入合法新名字后一次改两端；支持 `u` 一次同时撤销两端的修改。
- **回车展开标签对**：光标在 `<a>|</a>`（或 `<a>  |  </a>`）这类开始标签和配对闭合标签之间的空白间隙按回车，自动展开为：
  ```xml
  <a>
      |
  </a>
  ```
  光标落在中间行缩进末尾，闭合标签回到开始标签所在缩进，按一次 `u` 即可还原。不在标签间隙时回车保持原有行为（自动衔接 `mini.pairs` 的 `{}` 回车展开，否则普通换行），正文中间如 `<a>hel|lo</a>` 按回车就是普通换行。可用 `expand_cr = false` 关闭。
- 支持 `maven-compiler-plugin`、`ns:tag` 等含 `- . : _` 的标签名（不会像 `ciw` 那样被连字符截断）。
- 正确处理同名嵌套 `<item><item>x</item></item>`、自闭合标签 `<item/>`（不参与配对）和跨行标签属性；标签属性引号内的 `>` 不会干扰标签边界。
- 自动忽略注释 `<!-- ... -->`、CDATA `<![CDATA[ ... ]]>`、处理指令 `<? ... ?>` 和 `<!DOCTYPE ...>` 中的伪标签。

## 安装（lazy.nvim）

```lua
{
  "lhongyan/tagpair.nvim",
  ft = { "xml" },
  opts = {
    filetypes = { "xml" }, -- 可扩展 "xsd", "xsl", "svg" 等文件类型
    keymap = "grn",        -- buffer 局部普通模式快捷键；设为 false 关闭
    auto_sync = true,      -- InsertLeave 自动同步开关
    expand_cr = true,      -- 在 <tag>|</tag> 之间按回车自动展开为多行；false 关闭
  },
}
```

如果同时安装了 `nvim-ts-autotag`，建议关闭它对 `xml` 的 rename（HTML/JSX 不受影响）：

```lua
{
  "windwp/nvim-ts-autotag",
  opts = {
    per_filetype = {
      xml = { enable_rename = false },
    },
  },
}
```

## 用法

| 场景 | 操作 |
| --- | --- |
| 自动同步 | 光标在标签名上进入插入模式修改名字，按 `Esc` 自动改另一端 |
| 手动重命名 | 光标放在 `<tag ...>` 内任意位置（含属性区）按 `grn`，输入新名字回车；`Esc`/取消则不修改 |
| 撤销手动重命名 | 按一次 `u`，两端标签名同时恢复，不会回退更早的其他编辑 |
| 回车展开标签 | 光标在 `<tag>|</tag>` 间隙按 `Enter`，展开三行并缩进一级，光标在中间行；不在间隙则普通换行 |

公开 Lua API：

- `require("tagpair").rename(bufnr?)`：手动重命名光标所在标签对（`bufnr` 省略或传 `0` 表示当前 buffer）。
- `require("tagpair").sync_at_cursor(bufnr?)`：按光标所在标签名立即同步一次配对标签。

## 已知限制

- 采用纯文本栈配对而非完整 XML 校验器：不处理 DTD 内部子集 `<!DOCTYPE x [ ... ]>` 内部的复杂声明标记，也不处理交叉畸形嵌套（如 `<a><b></a></b>`）的精确语义配对。
- 标签名删空后不自动触发同步（输入合法名字后按 `Esc` 才会同步）。
- 只做重命名，不包含 `>` 自动补全闭合标签功能（如需后者可继续用 `nvim-ts-autotag` 的 close 功能，两者互不冲突）。

## 测试

```bash
bash tests/run.sh
```

使用 `nvim --headless --clean -l tests/test_tagpair.lua` 运行，不依赖任何第三方测试框架。
