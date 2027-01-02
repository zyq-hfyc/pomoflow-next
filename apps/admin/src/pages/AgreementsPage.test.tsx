import { App as AntApp } from 'antd'
import { act, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { beforeEach, describe, expect, test, vi } from 'vitest'
import AgreementsPage from './AgreementsPage'
import * as admin from '../services/admin'
import type { Agreement } from '../types'

vi.mock('../services/admin', () => ({
  listAgreements: vi.fn(),
  createAgreement: vi.fn(),
  updateAgreement: vi.fn(),
  publishAgreement: vi.fn(),
  deleteAgreement: vi.fn(),
}))

function makeAgreement(patch: Partial<Agreement>): Agreement {
  return {
    id: 'agr-1',
    agreement_type: 'privacy_policy',
    version: 1,
    title: 'PomoFlow 隐私政策',
    content_md: '# PomoFlow 隐私政策\n\n正文',
    content_html: '<h1>PomoFlow 隐私政策</h1>\n<p>正文</p>',
    title_en: 'PomoFlow Privacy Policy',
    content_md_en: '# PomoFlow Privacy Policy\n\nBody',
    content_html_en: '<h1>PomoFlow Privacy Policy</h1>\n<p>Body</p>',
    status: 'draft',
    created_ms: 1_767_000_000_000,
    published_ms: null,
    ...patch,
  }
}

function renderPage() {
  return render(
    <AntApp>
      <AgreementsPage />
    </AntApp>,
  )
}

describe('AgreementsPage', () => {
  beforeEach(() => {
    // 本仓 setup 只有 cleanup,没有 clearAllMocks:不清理的话调用计数跨测试累积
    vi.clearAllMocks()
    vi.mocked(admin.listAgreements).mockResolvedValue({
      items: [makeAgreement({})],
    })
  })

  test('渲染协议类型、版本、状态徽标与草稿操作', async () => {
    renderPage()
    expect(await screen.findByText('隐私政策')).toBeInTheDocument()
    expect(screen.getByText('v1')).toBeInTheDocument()
    expect(screen.getByText('草稿')).toBeInTheDocument()
    expect(screen.getByRole('button', { name: /新\s*建\s*版\s*本/ })).toBeInTheDocument()
    expect(screen.getByRole('button', { name: /编\s*辑/ })).toBeInTheDocument()
    expect(screen.getByRole('button', { name: /发\s*布/ })).toBeInTheDocument()
    // 冲排 React 尚未执行的调度任务,避免慢 CI 上遗留到环境拆除后
    await act(async () => {})
  }, 15000)

  test('已发布版本没有编辑/发布/删除按钮,只有查看', async () => {
    vi.mocked(admin.listAgreements).mockResolvedValue({
      items: [makeAgreement({ status: 'published', published_ms: 1_767_100_000_000 })],
    })
    renderPage()
    expect(await screen.findByText('已发布')).toBeInTheDocument()
    expect(screen.queryByRole('button', { name: /编\s*辑/ })).not.toBeInTheDocument()
    expect(screen.queryByRole('button', { name: /删\s*除/ })).not.toBeInTheDocument()
    expect(screen.getByRole('button', { name: /查\s*看/ })).toBeInTheDocument()
    await act(async () => {})
  }, 15000)

  test('发布确认弹窗明示不可撤销,携带 reason 调 publishAgreement 并刷新', async () => {
    vi.mocked(admin.publishAgreement).mockResolvedValue({
      id: 'agr-1', agreement_type: 'privacy_policy', version: 1, status: 'published',
    })
    renderPage()
    await screen.findByText('v1')

    fireEvent.click(screen.getByRole('button', { name: /发\s*布/ }))
    // 明示「不可撤销」红线文案
    expect(await screen.findByText('发布后立即生效且不可撤销')).toBeInTheDocument()
    fireEvent.change(screen.getByPlaceholderText(/商店提审合规版/), {
      target: { value: '商店提审' },
    })
    fireEvent.click(screen.getByRole('button', { name: /确\s*认\s*发\s*布/ }))

    await waitFor(() => {
      expect(admin.publishAgreement).toHaveBeenCalledWith('agr-1', '商店提审')
      expect(admin.listAgreements).toHaveBeenCalledTimes(2)
    })
    await act(async () => {})
  }, 15000)

  test('新建草稿:选择类型 + 填写正文后调 createAgreement', async () => {
    vi.mocked(admin.createAgreement).mockResolvedValue(
      makeAgreement({ id: 'agr-9', version: 2 }),
    )
    renderPage()
    await screen.findByText('v1')

    fireEvent.click(screen.getByRole('button', { name: /新\s*建\s*版\s*本/ }))
    const modal = await screen.findByText('新建协议版本')
    expect(modal).toBeInTheDocument()

    // antd Select 的 placeholder 不是原生 input placeholder,按 DOM 结构取下拉框
    const selectTrigger = document.querySelector('.ant-modal .ant-select-selector')
    expect(selectTrigger).not.toBeNull()
    fireEvent.mouseDown(selectTrigger as HTMLElement)
    fireEvent.click(await screen.findByText('权限使用说明'))
    // 标题 Input 与正文 TextArea 的占位文本都含「PomoFlow 隐私政策」,须精确区分
    fireEvent.change(screen.getByPlaceholderText('如:PomoFlow 隐私政策'), {
      target: { value: 'PomoFlow 权限使用说明' },
    })
    fireEvent.change(screen.getByPlaceholderText(/^# PomoFlow 隐私政策/), {
      target: { value: '# 权限使用说明\n\n| 权限 | 用途 |' },
    })
    // 英文版字段一并提交(单版本双渲染)
    fireEvent.change(screen.getByPlaceholderText('如:PomoFlow Privacy Policy'), {
      target: { value: 'PomoFlow Permissions Guide' },
    })
    fireEvent.change(screen.getByPlaceholderText(/^# PomoFlow Privacy Policy/), {
      target: { value: '# Permissions Guide\n\n| Permission | Purpose |' },
    })
    fireEvent.click(screen.getByRole('button', { name: /创\s*建\s*草\s*稿/ }))

    await waitFor(() => {
      expect(admin.createAgreement).toHaveBeenCalledWith(
        'permissions_guide',
        'PomoFlow 权限使用说明',
        '# 权限使用说明\n\n| 权限 | 用途 |',
        'PomoFlow Permissions Guide',
        '# Permissions Guide\n\n| Permission | Purpose |',
      )
    })
    await act(async () => {})
  }, 15000)

  test('编辑草稿预填当前标题与正文', async () => {
    vi.mocked(admin.updateAgreement).mockResolvedValue(makeAgreement({}))
    renderPage()
    await screen.findByText('v1')

    fireEvent.click(screen.getByRole('button', { name: /编\s*辑/ }))
    const textarea = await screen.findByDisplayValue(/# PomoFlow 隐私政策/)
    fireEvent.change(textarea, { target: { value: '# 修订版正文' } })
    fireEvent.click(screen.getByRole('button', { name: /保\s*存/ }))

    await waitFor(() => {
      expect(admin.updateAgreement).toHaveBeenCalledWith('agr-1', {
        title: 'PomoFlow 隐私政策',
        content_md: '# 修订版正文',
        title_en: 'PomoFlow Privacy Policy',
        content_md_en: '# PomoFlow Privacy Policy\n\nBody',
      })
    })
    await act(async () => {})
  }, 15000)

  test('编辑草稿预填中英双语内容', async () => {
    renderPage()
    await screen.findByText('v1')

    fireEvent.click(screen.getByRole('button', { name: /编\s*辑/ }))
    expect(
      await screen.findByDisplayValue('PomoFlow Privacy Policy'),
    ).toBeInTheDocument()
    // display-value 匹配做空白折叠归一,断言不能用含 \n 的字面量;
    // 前导「#」与英文标题输入框(值无 #)区分
    expect(
      screen.getByDisplayValue(/^# PomoFlow Privacy Policy\s*Body/),
    ).toBeInTheDocument()
    await act(async () => {})
  }, 15000)

  test('查看 Drawer 用服务端 content_html 预览', async () => {
    renderPage()
    await screen.findByText('v1')

    fireEvent.click(screen.getByRole('button', { name: /查\s*看/ }))
    const heading = await screen.findByRole('heading', { name: 'PomoFlow 隐私政策' })
    expect(heading.tagName).toBe('H1')
    await act(async () => {})
  }, 15000)

  test('预览 Drawer 双语 Tab:默认中文,切 English 出英文渲染', async () => {
    renderPage()
    await screen.findByText('v1')

    fireEvent.click(screen.getByRole('button', { name: /查\s*看/ }))
    expect(await screen.findByRole('heading', { name: 'PomoFlow 隐私政策' })).toBeInTheDocument()

    fireEvent.click(screen.getByRole('tab', { name: 'English' }))
    expect(
      await screen.findByRole('heading', { name: 'PomoFlow Privacy Policy' }),
    ).toBeInTheDocument()
    await act(async () => {})
  }, 15000)

  test('英文版缺失时 English Tab 显示补齐提示', async () => {
    vi.mocked(admin.listAgreements).mockResolvedValue({
      items: [makeAgreement({ content_html_en: '' })],
    })
    renderPage()
    await screen.findByText('v1')

    fireEvent.click(screen.getByRole('button', { name: /查\s*看/ }))
    await screen.findByRole('heading', { name: 'PomoFlow 隐私政策' })
    fireEvent.click(screen.getByRole('tab', { name: 'English' }))
    expect(await screen.findByText(/英文版尚未填写/)).toBeInTheDocument()
    await act(async () => {})
  }, 15000)
})
