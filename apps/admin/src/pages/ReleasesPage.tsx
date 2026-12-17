import { useCallback, useEffect, useState } from 'react'
import {
  Alert,
  App,
  Button,
  Card,
  Divider,
  Form,
  Input,
  Modal,
  Popconfirm,
  Space,
  Table,
  Tag,
  Typography,
  Upload,
} from 'antd'
import {
  CloudUploadOutlined,
  CopyOutlined,
  DeleteOutlined,
  PlusOutlined,
  ReloadOutlined,
} from '@ant-design/icons'
import {
  createRelease,
  deleteRelease,
  deleteReleaseAsset,
  listReleases,
  publishRelease,
  setReleaseAssetStatus,
  unpublishRelease,
  uploadReleaseAsset,
} from '../services/admin'
import type {
  Release,
  ReleaseAsset,
  ReleaseAssetStatus,
  ReleasePlatform,
  ReleaseStatus,
} from '../types'

const PLATFORMS: Array<{ value: ReleasePlatform; label: string }> = [
  { value: 'windows', label: 'Windows' },
  { value: 'linux', label: 'Linux' },
  { value: 'mac', label: 'macOS' },
  { value: 'ios', label: 'iOS' },
  { value: 'android', label: 'Android' },
  { value: 'harmony', label: '鸿蒙' },
]

const statusBadge: Record<ReleaseStatus, { text: string; color: string }> = {
  draft: { text: '草稿', color: 'default' },
  published: { text: '已发布', color: 'green' },
  unpublished: { text: '已下架', color: 'orange' },
}

const assetStatusBadge: Record<ReleaseAssetStatus, { text: string; color: string }> = {
  listed: { text: '已上架', color: 'green' },
  unlisted: { text: '已下架', color: 'orange' },
}

// 与 sync-server EXT_WHITELIST 对齐(单段扩展,.tar.gz 这类 v1 不支持)
const UPLOAD_ACCEPT = '.exe,.msi,.zip,.appimage,.deb,.rpm,.dmg,.pkg,.ipa,.apk,.hap,.app'

// 服务端未升级时列表资产没有 status 字段:兜底按已上架展示,不能白屏
function assetBadge(status: ReleaseAssetStatus | undefined) {
  return status ? assetStatusBadge[status] : assetStatusBadge.listed
}

function formatSize(bytes: number): string {
  if (bytes >= 1 << 30) return `${(bytes / (1 << 30)).toFixed(2)} GiB`
  if (bytes >= 1 << 20) return `${(bytes / (1 << 20)).toFixed(1)} MiB`
  if (bytes >= 1 << 10) return `${(bytes / (1 << 10)).toFixed(0)} KiB`
  return `${bytes} B`
}

function time(value: number | null): string {
  return value ? new Date(value).toLocaleString() : '—'
}

export default function ReleasesPage() {
  const { message } = App.useApp()
  const [releases, setReleases] = useState<Release[]>([])
  const [downloadBase, setDownloadBase] = useState('')
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState('')
  const [creating, setCreating] = useState(false)
  const [submitting, setSubmitting] = useState(false)
  // 「新建版本」弹窗内各平台已选待上传的安装包(File 是句柄,不占内存)
  const [pendingFiles, setPendingFiles] = useState<Partial<Record<ReleasePlatform, File>>>({})
  const [form] = Form.useForm()

  const load = useCallback(async (): Promise<Release[]> => {
    setLoading(true)
    setError('')
    try {
      const result = await listReleases()
      setReleases(result.items)
      setDownloadBase(result.download_base_url)
      return result.items
    } catch (err) {
      setError(err instanceof Error ? err.message : '版本列表加载失败')
      return []
    } finally {
      setLoading(false)
    }
  }, [])

  useEffect(() => { void load() }, [load])

  // 创建版本 + 顺序上传弹窗内已选的各平台安装包;
  // 版本先落库,个别平台失败不吞掉已成功部分(可稍后展开行重传)
  const onCreate = async () => {
    let values: { version: string; notes?: string }
    try {
      values = await form.validateFields()
    } catch {
      return
    }
    setSubmitting(true)
    try {
      const created = await createRelease(values.version, values.notes ?? '')
      const picks = PLATFORMS.filter((p) => pendingFiles[p.value])
      const failed: string[] = []
      for (const p of picks) {
        try {
          await uploadReleaseAsset(created.id, p.value, pendingFiles[p.value]!)
        } catch (err) {
          failed.push(`${p.label}(${err instanceof Error ? err.message : '上传失败'})`)
        }
      }
      if (failed.length > 0) {
        message.warning(`版本 ${created.version} 已创建,但以下平台上传失败:${failed.join(';')},可稍后在列表「+」展开重传`)
      } else {
        message.success(picks.length
          ? `版本 ${created.version} 已创建,${picks.length} 个平台安装包上传完成`
          : `版本 ${created.version} 已创建(草稿)`)
      }
      closeCreateModal()
      await load()
    } catch (err) {
      if (err instanceof Error) message.error(err.message)
    } finally {
      setSubmitting(false)
    }
  }

  const closeCreateModal = () => {
    setCreating(false)
    setPendingFiles({})
    form.resetFields()
  }

  const onTogglePublish = async (release: Release, publish: boolean) => {
    try {
      if (publish) {
        await publishRelease(release.id)
        message.success(`版本 ${release.version} 已发布,官网立即可见`)
      } else {
        await unpublishRelease(release.id)
        message.success(`版本 ${release.version} 已下架`)
      }
      await load()
    } catch (err) {
      message.error(err instanceof Error ? err.message : '操作失败')
    }
  }

  const onDeleteRelease = async (release: Release) => {
    try {
      await deleteRelease(release.id)
      message.success(`版本 ${release.version} 已删除`)
      await load()
    } catch (err) {
      message.error(err instanceof Error ? err.message : '删除失败')
    }
  }

  const onUpload = async (release: Release, platform: ReleasePlatform, file: File) => {
    try {
      await uploadReleaseAsset(release.id, platform, file)
      message.success(`${file.name} 上传成功(${PLATFORMS.find((p) => p.value === platform)?.label})`)
      await load()
    } catch (err) {
      message.error(err instanceof Error ? err.message : '上传失败')
    }
  }

  const onDeleteAsset = async (release: Release, asset: ReleaseAsset) => {
    try {
      await deleteReleaseAsset(release.id, asset.id)
      message.success(`已移除 ${asset.filename}`)
      await load()
    } catch (err) {
      message.error(err instanceof Error ? err.message : '移除失败')
    }
  }

  const onToggleAssetListed = async (release: Release, asset: ReleaseAsset) => {
    const platformLabel = PLATFORMS.find((p) => p.value === asset.platform)?.label ?? asset.platform
    const list = asset.status !== 'listed'
    try {
      await setReleaseAssetStatus(release.id, asset.id, list ? 'list' : 'unlist')
      message.success(
        list
          ? `${platformLabel} 安装包已上架,官网/更新清单可见`
          : `${platformLabel} 安装包已下架,官网/更新清单不再展示该平台`,
      )
      await load()
    } catch (err) {
      message.error(err instanceof Error ? err.message : '操作失败')
    }
  }

  const onCopyLink = async (asset: ReleaseAsset) => {
    try {
      await navigator.clipboard.writeText(`${downloadBase}${asset.download_path}`)
      message.success('下载链接已复制')
    } catch {
      message.error('复制失败,请手动拼接:' + downloadBase + asset.download_path)
    }
  }

  // 单平台行:平台名标签 + 该平台专属上传按钮 + 资产信息 + 上架/下架/删除
  const platformRow = (release: Release, platform: { value: ReleasePlatform; label: string }) => {
    const existing = release.assets.find((asset) => asset.platform === platform.value)
    return (
      <div key={platform.value}>
        <Space size={8} wrap>
          <Typography.Text strong style={{ display: 'inline-block', width: 72 }}>
            {platform.label}
          </Typography.Text>
          <Upload
            showUploadList={false}
            accept={UPLOAD_ACCEPT}
            customRequest={({ file, onSuccess, onError }) => {
              void onUpload(release, platform.value, file as File)
                .then(() => onSuccess?.({}))
                .catch((err) => onError?.(err))
            }}
          >
            <Button size="small" icon={<CloudUploadOutlined />}>
              {existing ? `替换 ${platform.label} 安装包` : `上传 ${platform.label} 安装包`}
            </Button>
          </Upload>
          {existing && (
            <>
              <Tag color={assetBadge(existing.status).color}>
                {assetBadge(existing.status).text}
              </Tag>
              <Typography.Text type="secondary" style={{ fontSize: 12 }}>
                {existing.filename} · {formatSize(existing.size_bytes)} ·
                {' '}{existing.sha256.slice(0, 8)} · {existing.download_count} 次下载
              </Typography.Text>
              <Button size="small" type="text" icon={<CopyOutlined />}
                onClick={() => void onCopyLink(existing)}>
                复制链接
              </Button>
              <Popconfirm
                title={
                  existing.status === 'listed'
                    ? `下架后官网与更新清单将不再展示 ${platform.label} 安装包,确认?`
                    : `重新上架 ${platform.label} 安装包?`
                }
                onConfirm={() => void onToggleAssetListed(release, existing)}
              >
                <Button size="small">
                  {existing.status === 'listed' ? `下架 ${platform.label}` : `上架 ${platform.label}`}
                </Button>
              </Popconfirm>
            </>
          )}
          {existing && release.status !== 'published' && (
            <Popconfirm title="确认移除该平台安装包?" onConfirm={() => void onDeleteAsset(release, existing)}>
              <Button size="small" type="text" danger icon={<DeleteOutlined />} />
            </Popconfirm>
          )}
        </Space>
      </div>
    )
  }

  return (
    <Card>
      <div className="page-heading">
        <div>
          <Typography.Title level={3}>发布分发</Typography.Title>
          <Typography.Text type="secondary">
            建版本 → 上传各平台安装包(默认草稿)→ 整版发布后官网立即可见。
            展开版本左侧「+」:每个平台可单独上传/替换,也可单独上架/下架(不影响其他平台)。
          </Typography.Text>
        </div>
        <Space>
          <Button icon={<ReloadOutlined />} onClick={() => void load()}>刷新</Button>
          <Button type="primary" icon={<PlusOutlined />} onClick={() => setCreating(true)}>新建版本</Button>
        </Space>
      </div>
      {error && <Alert type="error" showIcon message={error} style={{ marginBottom: 16 }} />}
      <Table<Release>
        rowKey="id"
        loading={loading}
        dataSource={releases}
        pagination={false}
        expandable={{
          expandedRowRender: (release) => (
            <Space direction="vertical" size={8} style={{ width: '100%' }}>
              {PLATFORMS.map((platform) => platformRow(release, platform))}
            </Space>
          ),
        }}
        columns={[
          {
            title: '版本',
            dataIndex: 'version',
            key: 'version',
            render: (value: string) => <Typography.Text strong>v{value}</Typography.Text>,
          },
          {
            title: '状态',
            dataIndex: 'status',
            key: 'status',
            render: (value: ReleaseStatus) => (
              <Tag color={statusBadge[value].color}>{statusBadge[value].text}</Tag>
            ),
          },
          {
            title: '资产',
            key: 'assets',
            render: (_, row) => `${row.assets.length} / ${PLATFORMS.length} 平台`,
          },
          { title: '创建时间', key: 'created', render: (_, row) => time(row.created_ms) },
          { title: '发布时间', key: 'published', render: (_, row) => time(row.published_ms) },
          {
            title: '操作',
            key: 'action',
            render: (_, row) => (
              <Space size={4}>
                {row.status !== 'published' && (
                  <Button size="small" type="primary" ghost onClick={() => void onTogglePublish(row, true)}>
                    整版发布
                  </Button>
                )}
                {row.status === 'published' && (
                  <Popconfirm
                    title="整版下架:官网与更新清单将隐藏该版本全部平台。如只需下架某个平台,请展开左侧「+」操作对应平台。确认整版下架?"
                    onConfirm={() => void onTogglePublish(row, false)}
                  >
                    <Button size="small">整版下架</Button>
                  </Popconfirm>
                )}
                {row.status !== 'published' && (
                  <Popconfirm
                    title="删除后不可恢复,确认?"
                    onConfirm={() => void onDeleteRelease(row)}
                  >
                    <Button size="small" danger>删除</Button>
                  </Popconfirm>
                )}
              </Space>
            ),
          },
        ]}
      />
      <Modal
        title="新建版本"
        open={creating}
        onOk={() => void onCreate()}
        onCancel={closeCreateModal}
        okText="创建"
        cancelText="取消"
        confirmLoading={submitting}
        cancelButtonProps={{ disabled: submitting }}
        width={720}
      >
        <Form form={form} layout="vertical">
          <Form.Item
            name="version"
            label="版本号"
            rules={[{ required: true, message: '版本号必填,如 0.2.1' }]}
          >
            <Input placeholder="0.2.1" />
          </Form.Item>
          <Form.Item name="notes" label="更新说明">
            <Input.TextArea rows={3} placeholder="面向官网展示的更新说明(支持换行)" />
          </Form.Item>
        </Form>
        <Divider orientation="left" plain style={{ margin: '4px 0 12px' }}>
          各平台安装包(可选,创建时一并上传)
        </Divider>
        <Space direction="vertical" size={8} style={{ width: '100%' }}>
          {PLATFORMS.map((platform) => {
            const picked = pendingFiles[platform.value]
            return (
              <Space key={platform.value} size={8} wrap>
                <Typography.Text strong style={{ display: 'inline-block', width: 72 }}>
                  {platform.label}
                </Typography.Text>
                <Upload
                  showUploadList={false}
                  accept={UPLOAD_ACCEPT}
                  // 只暂存文件句柄,点「创建」后随版本一并上传
                  beforeUpload={(file) => {
                    setPendingFiles((prev) => ({ ...prev, [platform.value]: file }))
                    return false
                  }}
                >
                  <Button icon={<CloudUploadOutlined />}>
                    {picked ? `重选 ${platform.label} 安装包` : `选择 ${platform.label} 安装包`}
                  </Button>
                </Upload>
                {picked && (
                  <>
                    <Typography.Text type="secondary" style={{ fontSize: 12 }}>
                      {picked.name} · {formatSize(picked.size)}
                    </Typography.Text>
                    <Button
                      size="small"
                      type="text"
                      danger
                      icon={<DeleteOutlined />}
                      onClick={() => setPendingFiles((prev) => {
                        const next = { ...prev }
                        delete next[platform.value]
                        return next
                      })}
                    />
                  </>
                )}
              </Space>
            )
          })}
        </Space>
      </Modal>
    </Card>
  )
}
