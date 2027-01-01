// Runs inside ego-browser nodejs. Only this task's p1 and randomized connector.
import * as fs from 'node:fs/promises'
export async function run([app, action, dir]) {
  const file = name => new URL(name,dir)
  const log = event => console.log('GL '+event)
  const space = 'GemLatch '+app
  let stage='OPEN'
  const task = action==='connect' ? await createTaskSpace(space) : await useTaskSpace(space)
  if (action==='finish') {
    await task.finish({keep:[]})
    log('SUCCESS')
    return
  }
  const p=task.page('p1')
  const settings='https://gemini.google.com/customize/connectors'
  const text = async (s,ms=12000) => p.waitForFunction(
    value=>document.body.innerText.includes(value),s,{timeout:ms})
  const ref = async pattern => {
    const lines=(await p.snapshot()).split('\n').filter(x=>pattern.test(x))
    const id=lines.length===1 && lines[0].match(/@\d+/)?.[0]
    if (!id) throw Error('Unexpected UI')
    return id
  }
  const click=async pattern=>p.click(await ref(pattern))
  const checkOrigin=async()=>{
    if (new URL(await p.url()).origin!=='https://gemini.google.com') throw Error('Origin')
  }
  const settingsPage=async()=>{
    await p.goto(settings)
    await checkOrigin()
    await p.waitForFunction(()=>document.querySelector('input[placeholder="搜索"]') ||
        document.body.innerText.includes('登录'),undefined,{timeout:15000})
  }
  try {
    if(action==='connect'){
      await fs.writeFile(file('opened'),'1')
      stage='SETTINGS'
      await settingsPage()
      stage='ADD'
      await click(/button.*创建自定义应用/)
      await text('MCP 服务器网址')
      const url=await fs.readFile(file('link.txt'),'utf8')
      if(!/^https:\/\/[a-z0-9-]+\.ngrok(?:-free)?\.(app|dev|io)\/mcp\/[\w-]{43}$/.test(url))throw Error()
      await checkOrigin()
      await p.fill(await ref(/textbox.*input\[name="url"\]/),url)
      if(!await p.evaluate(v=>document.querySelector('input[name=url]')?.value===v,url))throw Error()
      await click(/button.*"下一个"/)
      stage='LINK_ONCE'
      await text('我了解并接受关联此自定义应用')
      const modal=await p.snapshot()
      if(!modal.includes('关联此 MCP 服务器') || !modal.includes(url))throw Error()
      await p.click('text=我了解并接受关联此自定义应用')
      await click(/button.*"关联"/)
      stage='TOOLS'
      await text('保存自定义应用',35000)
      const tools=await p.snapshot()
      const names=[...tools.matchAll(/"check"\s*\n\s*"([^"]+)"/g)].map(m=>m[1])
      if(!tools.includes('"'+app+'"') || names.sort().join(',')!=='get_pending_task,read_sample') throw Error()
      await fs.writeFile(file('saving'),'1')
      await click(/button.*"关联"/)
      stage='LINKED'
      await text('已关联，可以使用了',20000)
      log('CONNECTED_READ_ONLY')
    } else if(action==='review'||action==='retry'){
      stage='NEW_CHAT'
      await checkOrigin()
      await p.goto('https://gemini.google.com/app')
      await p.waitForFunction(()=>!!document.querySelector('[contenteditable=true]'),undefined,{timeout:14000})
      await checkOrigin()
      if(new URL(await p.url()).pathname!=='/app')throw Error()
      await click(/textfield.*为 Gemini 输入提示/)
      stage='MENTION'
      await p.keyboard.type('@'+app)
      await p.waitForFunction(n=>Array.from(document.querySelectorAll('button')).some(b=>b.getAttribute('aria-label')===n),app,{timeout:10000})
      await click(new RegExp('menuitem .*aria-label="'+app+'"'))
      await p.keyboard.insertText(' Call get_pending_task, then read_sample from '+app+' only. Complete the review from that task using no other tools or personal information. Return the requested REVIEW and DONE lines in plain text including the ID from the file. No changes.')
      stage='VERIFY_MENTION'
      const composer=await p.snapshot()
      if(!composer.includes('"'+app+'"') || composer.includes('"@'+app+' '))throw Error()
      stage='SEND'
      await click(/button.*aria-label="发送"/)
      log('SENT_ONCE')
      stage='REPLY'
      await p.waitForFunction(()=>{
        const body=document.body.innerText
        const asking=/Allow once|Always allow|允许一次|始终允许|仅允许这一次/.test(body)
        const unavailable=/don't have access|do not have access|don't have the ability|unable to access|cannot access|can't access|no access to|无法访问|工具不可用|没有权限访问/i.test(body)
        const done=/DONE\s*[:#-]?\s*[a-f0-9]{12}/i.test(body)
        return asking || ((done || unavailable) && !document.querySelector('button[aria-label="停止回答"]'))
      },undefined,{timeout:145000})
      const body=await p.evaluate(()=>document.body.innerText)
      if(/Allow once|Always allow|允许一次|始终允许|仅允许这一次/.test(body)){
        log('APPROVAL_REQUIRED')
        throw Error()
      }
      const answer=body.match(/REVIEW\s*[:#-]?\s*([a-f0-9]{12})[\s\S]{15,6000}?DONE\s*[:#-]?\s*\1/i)?.[0]
      if(!answer){
        if(/don't have access|do not have access|don't have the ability|unable to access|cannot access|can't access|no access to|无法访问|工具不可用|没有权限访问/i.test(body)){
          log('TOOLS_UNAVAILABLE')
          log('SUCCESS')
          return
        }
        throw Error()
      }
      const url=new URL(await p.url())
      await fs.writeFile(file('result.json'),JSON.stringify({answer,url:url.origin+url.pathname}))
      log('REPLY_READ')
    } else if(action==='remove'){
      stage='FIND_APP'
      await settingsPage()
      await p.fill(await ref(/searchbox.*搜索/),app)
      await text(app,12000)
      const menu=new RegExp('button.*“'+app+'”的更多选项')
      await click(menu)
      stage='REMOVE'
      const lines=(await p.snapshot()).split('\n')
      const idx=lines.findIndex(x=>x.includes('"delete"'))
      const item=lines[idx-1]?.match(/menuitem (@\d+)/)
      if(!item || !lines[idx+1]?.includes('"删除"') || !lines.some(x=>x.includes('“'+app+'”的选项')))throw Error()
      await p.click(item[1])
      await text('要移除“'+app+'”吗')
      await click(/button.*"移除"/)
      await text('自定义应用已移除',15000)
      log('APP_REMOVED')
    } else throw Error()
    log('SUCCESS')
  } catch {
    log('FAILED_'+stage)
    const login=await p.evaluate(()=>location.host==='accounts.google.com'||!!document.querySelector('input[type=password]:not([placeholder])')).catch(()=>false)
    if(login){await task.handOff();log('HANDOFF')}
    throw Error(stage)
  }
}
