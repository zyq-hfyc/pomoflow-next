import { App as AntApp } from 'antd'
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { beforeEach, describe, expect, test, vi } from 'vitest'
import ReleasesPage from './ReleasesPage'
import * as admin from '../services/admin'
import type { Release } from '../types'

vi.mock('../services/admin', () => ({
  listReleases: vi.fn(),
  createRelease: vi.fn(),
  uploadReleaseAsset: vi.fn(),
  publishRelease: vi.fn(),
  unpublishRelease: vi.fn(),
  deleteRelease: vi.fn(),
  deleteReleaseAsset: vi.fn(),
  setReleaseAssetStatus: vi.fn(),
}))

const draft: Release = {
  id: 'rel-1',
  version: '0.2.1',
  notes: '',
  status: 'draft',
  created_ms: 1_767_000_000_000,
  published_ms: null,
  assets: [],
}

function renderPage() {
  return render(
    <AntApp>
      <ReleasesPage />
    </AntApp>,
  )
}

describe('ReleasesPage', () => {
  beforeEach(() => {
    vi.mocked(admin.listReleases).mockResolvedValue({
      items: [draft],
      download_base_url: 'https://download.example.com',
    })
  })

  test('渲染版本列表、状态徽标与发布按钮', async () => {
    renderPage()
    expect(await screen.findByText('v0.2.1')).toBeInTheDocument()
    expect(screen.getByText('草稿')).toBeInTheDocument()
    // 版本级按钮为「整版发布」(与展开行内单平台上/下架区分)
    expect(screen.getByRole('button', { name: /整\s*版\s*发\s*布/ })).toBeInTheDocument()
    expect(screen.getByRole('button', { name: /新\s*建\s*版\s*本/ })).toBeInTheDocument()
    // 冲排 React 尚未执行的调度任务,避免慢 CI 上遗留到环境拆除后
    await act(async () => {})
  })

  test('点击发布调用 publishRelease 并刷新列表', async () => {
    vi.mocked(admin.publishRelease).mockResolvedValue({ id: 'rel-1', status: 'published' })
    renderPage()

    // 先等数据渲染成行(慢环境下表格初载可超 findByRole 默认 1s),再点行内「整版发布」
    await screen.findByText('v0.2.1')
    fireEvent.click(screen.getByRole('button', { name: /整\s*版\s*发\s*布/ }))

    await waitFor(() => {
      expect(admin.publishRelease).toHaveBeenCalledWith('rel-1')
      expect(admin.listReleases).toHaveBeenCalledTimes(2)
    })
    // listReleases 调用数达标 ≠ reload 的 setState 已渲染完;冲排干净再结束
    await act(async () => {})
  })

  test('展开行按平台标注上传入口,已上架资产可单独下架', async () => {
    const withAsset: Release = {
      ...draft,
      status: 'published',
      assets: [{
        id: 'asset-1',
        platform: 'windows',
        filename: 'PomoFlow_0.2.1_x64-setup.exe',
        size_bytes: 2048,
        sha256: 'abcdef1234567890',
        download_count: 5,
        created_ms: 1_767_000_000_000,
        status: 'listed',
        download_path: '/api/public/download/asset-1',
      }],
    }
    vi.mocked(admin.listReleases).mockResolvedValue({
      items: [withAsset],
      download_base_url: 'https://download.example.com',
    })
    vi.mocked(admin.setReleaseAssetStatus).mockResolvedValue({ id: 'asset-1', status: 'unlisted' })
    const { container } = renderPage()
    await screen.findByText('v0.2.1')

    const expandIcon = container.querySelector('.ant-table-row-expand-icon')
    expect(expandIcon).not.toBeNull()
    fireEvent.click(expandIcon as HTMLElement)

    const expanded = await waitFor(() => {
      const el = container.querySelector('.ant-table-expanded-row')
      expect(el).not.toBeNull()
      return el as HTMLElement
    })
    // 六个平台各有明确标签与专属上传按钮(按钮可访问名含 antd 图标的 aria-label,用正则匹配)
    for (const label of ['Windows', 'Linux', 'macOS', 'iOS', 'Android', '鸿蒙']) {
      expect(within(expanded).getByText(label)).toBeInTheDocument()
    }
    expect(within(expanded).getByRole('button', { name: /上传 Android 安装包/ })).toBeInTheDocument()
    expect(within(expanded).getByRole('button', { name: /替换 Windows 安装包/ })).toBeInTheDocument()
    expect(within(expanded).getByText('已上架')).toBeInTheDocument()

    // 单平台下架:点「下架 Windows」→ Popconfirm 确认(admin 未配 zh-CN,按钮是 OK)→ unlist
    fireEvent.click(within(expanded).getByRole('button', { name: '下架 Windows' }))
    fireEvent.click(await screen.findByRole('button', { name: 'OK' }))
    await waitFor(() => {
      expect(admin.setReleaseAssetStatus).toHaveBeenCalledWith('rel-1', 'asset-1', 'unlist')
    })
    await act(async () => {})
  }, 15000)

  test('新建版本弹窗内直接选择各平台安装包,创建时一并上传', async () => {
    vi.mocked(admin.createRelease).mockResolvedValue({ ...draft, id: 'rel-9', version: '0.3.0' })
    vi.mocked(admin.uploadReleaseAsset).mockResolvedValue({
      id: 'asset-new',
      platform: 'android',
      filename: 'PomoFlow-0.3.0.apk',
      size_bytes: 9,
      sha256: 'deadbeef',
      download_count: 0,
      created_ms: 1_767_000_000_000,
      status: 'listed',
      download_path: '/api/public/download/asset-new',
    })
    renderPage()
    await screen.findByText('v0.2.1')

    fireEvent.click(screen.getByRole('button', { name: /新\s*建\s*版\s*本/ }))
    // 弹窗一打开就有六平台各自的选择按钮(按钮可访问名含图标 aria-label,用正则匹配)
    expect(await screen.findByRole('button', { name: /选择 Windows 安装包/ })).toBeInTheDocument()
    expect(screen.getByRole('button', { name: /选择 macOS 安装包/ })).toBeInTheDocument()
    expect(screen.getByRole('button', { name: /选择 Android 安装包/ })).toBeInTheDocument()
    expect(screen.getByRole('button', { name: /选择 鸿蒙 安装包/ })).toBeInTheDocument()

    // 选 Android 安装包(弹窗内文件选择框与 PLATFORMS 顺序一致:android 是第 5 个)
    const file = new File(['apk-bytes'], 'PomoFlow-0.3.0.apk', { type: 'application/octet-stream' })
    const fileInputs = document.querySelectorAll('.ant-modal input[type="file"]')
    expect(fileInputs.length).toBe(6)
    fireEvent.change(fileInputs[4], { target: { files: [file] } })
    expect(await screen.findByText(/PomoFlow-0\.3\.0\.apk/)).toBeInTheDocument()

    fireEvent.change(screen.getByPlaceholderText('0.2.1'), { target: { value: '0.3.0' } })
    fireEvent.click(screen.getByRole('button', { name: /创\s*建/ }))

    // 先建版本拿到 id,再把已选安装包传到对应平台
    await waitFor(() => {
      expect(admin.createRelease).toHaveBeenCalledWith('0.3.0', '')
      expect(admin.uploadReleaseAsset).toHaveBeenCalledWith('rel-9', 'android', file)
    })
    await act(async () => {})
    // 本机慢环境下此测试含六平台弹窗 + 文件选择 + 上传,实测超 15s,提到 30s(CI 无感)
  }, 30000)
})
