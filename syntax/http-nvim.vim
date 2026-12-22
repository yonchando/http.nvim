if exists("b:current_syntax")
  finish
endif

syn sync fromstart
syn spell notoplevel

" Header lines:  "Env: dev", "File: api.http"
syn match httpNvimHeader     /^[A-Z][a-z][^:]*:/
" First line:  "󰘥 Help<g?> Keymap<?>"
syn match httpNvimHelpLine   /\%1l.*/ contains=httpNvimHelpIcon,httpNvimHelpHeader,httpNvimHelpTag
syn match httpNvimHelpIcon   /^\S\+/ contained
syn match httpNvimHelpHeader /\%(Help\|Keymap\)\ze</ contained
syn match httpNvimHelpTag    /<[^>]\+>/ contained

" Sections:  "Environment variables (2)", "Collection (3)" ... until blank line
syn region httpNvimSection start=/^\%(.*(\d\+)$\)\@=/ end=/^$/ contains=httpNvimHeading,httpNvimDisabled,httpNvimEntry,httpNvimFold,httpNvimItemCount,httpNvimMethod
syn match httpNvimHeading /^[A-Z][a-z][^:]*\ze (\d\+)$/ contained nextgroup=httpNvimCount skipwhite
syn match httpNvimCount   /(\d\+)/hs=s+1,he=e-1 contained

" Section entries:  "KEY = value", and "# KEY = value" when disabled
syn match httpNvimDisabled /^# .*$/ contained
syn match httpNvimEntry  /^\S\+\ze\s*=/ contained nextgroup=httpNvimEquals skipwhite
syn match httpNvimEquals /=/ contained nextgroup=httpNvimValue skipwhite
syn match httpNvimValue  /.*$/ contained

" Section items:  "(3) auth", nested as "  ▸ (1) profile"
syn match httpNvimFold      /^\s*\zs[▸▾]/ contained nextgroup=httpNvimFoldCount skipwhite
syn match httpNvimItemCount /^\s*\zs(\d\+)/hs=s+1,he=e-1 contained nextgroup=httpNvimItem skipwhite
syn match httpNvimFoldCount /(\d\+)/hs=s+1,he=e-1 contained nextgroup=httpNvimItem skipwhite

" Requests:  "    GET list users", and " ƒ" after an item that has scripts
syn match httpNvimMethod /^\s*\zs\%(GET\|POST\|PUT\|PATCH\|DELETE\|HEAD\|OPTIONS\|WEBSOCKET\)\ze\s\+[^=[:space:]]/ contained nextgroup=httpNvimRequest skipwhite
syn match httpNvimRequest /.\{-}\ze\%( ƒ\)\=$/ contained nextgroup=httpNvimScriptMark
syn match httpNvimItem      /.\{-}\ze\%( ƒ\)\=$/ contained nextgroup=httpNvimScriptMark
syn match httpNvimScriptMark / ƒ$/ contained

hi def link httpNvimHelpHeader httpNvimHeader
hi def link httpNvimHelpIcon   httpNvimHelpHeader
hi def link httpNvimHeader     Label
hi def link httpNvimHelpTag    Tag
hi def link httpNvimHeading    PreProc
hi def link httpNvimCount      Number
hi def link httpNvimEntry      Identifier
hi def link httpNvimEquals     Operator
hi def link httpNvimValue      String
hi def link httpNvimDisabled   Comment
hi def link httpNvimItemCount  httpNvimCount
hi def link httpNvimFoldCount  httpNvimItemCount
hi def link httpNvimItem       Directory
hi def link httpNvimFold       Special
hi def link httpNvimMethod     Keyword
hi def link httpNvimScriptMark Special
hi def link httpNvimUrl        Comment
hi def httpNvimCut gui=underline cterm=underline
hi def link httpNvimCopy httpNvimCut

let b:current_syntax = "http-nvim"
