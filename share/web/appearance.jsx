import React, { useState } from 'react'
import { Sun, Moon, Monitor } from 'lucide-react'
import { Button } from './ui/button'
import {
  DropdownMenu,
  DropdownMenuTrigger,
  DropdownMenuContent,
  DropdownMenuRadioGroup,
  DropdownMenuRadioItem,
  DropdownMenuLabel,
} from './ui/dropdown-menu'

const system = matchMedia('(prefers-color-scheme: dark)')
const key = 'mdx.appearance'
const options = [
  ['system', '跟随系统', Monitor],
  ['light', '浅色', Sun],
  ['dark', '深色', Moon],
]
let choice = 'system'
try {
  choice =
    options.find(([id]) => id === localStorage.getItem(key))?.[0] || choice
} catch {}
function apply() {
  const dark = choice === 'system' ? system.matches : choice === 'dark'
  document.documentElement.classList.toggle('dark', dark)
}
system.addEventListener('change', apply)
apply()

export function Appearance() {
  const [mode, set] = useState(choice)
  const Icon = options.find(([id]) => id === mode)[2]
  return (
    <DropdownMenu>
      <DropdownMenuTrigger asChild>
        <Button
          size="icon"
          variant="ghost"
          aria-label="阅读外观"
          title="阅读外观"
        >
          <Icon />
        </Button>
      </DropdownMenuTrigger>
      <DropdownMenuContent align="end">
        <DropdownMenuLabel>阅读外观</DropdownMenuLabel>
        <DropdownMenuRadioGroup
          value={mode}
          onValueChange={(value) => {
            choice = value
            apply()
            set(value)
            try {
              localStorage.setItem(key, value)
            } catch {}
          }}
        >
          {options.map(([id, label, Symbol]) => (
            <DropdownMenuRadioItem value={id} key={id}>
              <Symbol />
              {label}
            </DropdownMenuRadioItem>
          ))}
        </DropdownMenuRadioGroup>
      </DropdownMenuContent>
    </DropdownMenu>
  )
}
