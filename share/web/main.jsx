import React from 'react'
import { createRoot } from 'react-dom/client'
import { id, pair } from './common'
import {Playground} from './playground'
import { Shared } from './reader'
import { Manage } from './manage'
window.onhashchange = () => location.reload()
createRoot(document.getElementById('app')).render(
  id==='playground' ? <Playground/> : id && !pair ? <Shared /> : <Manage />,
)
