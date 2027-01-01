import React from 'react'
import { createRoot } from 'react-dom/client'
import { id, pair } from './common'
import { Shared } from './reader'
import { Manage } from './manage'
window.onhashchange = () => location.reload()
createRoot(document.getElementById('app')).render(
  id && !pair ? <Shared /> : <Manage />,
)
