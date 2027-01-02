import { useCallback, useEffect, useMemo, useState } from 'react'
import {
  Alert,
  App,
  Button,
  Card,
  Drawer,
  Form,
  Input,
  Modal,
  Popconfirm,
  Select,
  Space,
  Table,
  Tag,
  Typography,
} from 'antd'
import { EyeOutlined, FileAddOutlined, ReloadOutlined } from '@ant-design/icons'
import {
  createAgreement,
  deleteAgreement,
  listAgreements,
  publishAgreement,
  updateAgreement,
} from '../services/admin'
import type { Agreement, AgreementStatus, AgreementType } from '../types'

const AGREEMENT_TYPES: Array<{ value: AgreementType; label: string }> = [
  { value: 'service_agreement', label: '用户服务协议' },
  { value: 'privacy_policy', label: '隐私政策' },
  { value: 'collection_list', label: '个人信息收集清单' },
  { value: 'sdk_shared_list', label: '第三方SDK与共享信息清单' },
  { value: 'permissions_guide', label: '权限使用说明' },
]

const typeLabel: Record<AgreementType, string> = Object.fromEntries(
  AGREEMENT_TYPES.map((t) => [t.value, t.label]),
) as Record<AgreementType, string>

const statusBadge: Record<AgreementStatus, { text: string; color: string }> = {
  draft: { text: '草稿', color: 'default' },
  published: { text: '已发布', color: 'green' },
  retired: { text: '已退役', color: 'orange' },
}

function time(value: number | null): string {
  return value ? new Date(value).toLocaleString() : '—'
}

interface EditFormValues {
  title?: string
  content_md: string
  reason?: string
}

export default function AgreementsPage() {
  const { message } = App.useApp()
  const [agreements, setAgreements] = useState<Agreement[]>([])
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState('')
  const [creating, setCreating] = useState(false)
  const [submitting, setSubmitting] = useState(false)
  const [editing, setEditing] = useState<Agreement | null>(null)
  const [publishing, setPublishing] = useState<Agreement | null>(null)
  const [viewing, setViewing] = useState<Agreement | null>(null)
  const [createForm] = Form.useForm<EditFormValues & { agreement_type: AgreementType }>()
  const [editForm] = Form.useForm<EditFormValues>()
  const [publishForm] = Form.useForm<{ reason?: string }>()

  const load = useCallback(async () => {
    setLoading(true)
    setError('')
    try {
      const result = await listAgreements()
      setAgreements(result.items)
    } catch (err) {
      setError(err instanceof Error ? err.message : '协议列表加载失败')
    } finally {
      setLoading(false)
    }
  }, [])

  useEffect(() => { void load() }, [load])

  // 按 type 分组、type 内版本号倒序(最新在上),再按类型固定顺序排列
  const rows = useMemo(() => {
    const order = new Map(AGREEMENT_TYPES.map((t, i) => [t.value, i]))
    return [...agreements].sort((a, b) =>
      (order.get(a.agreement_type) ?? 99) - (order.get(b.agreement_type) ?? 99)
        || b.version - a.version,
    )
  }, [agreements])

  const closeModals = () => {
    setCreating(false)
    setEditing(null)
    setPublishing(null)
    createForm.resetFields()
    editForm.resetFields()
    publishForm.resetFields()
  }

  const onCreate = async () => {
    let values: EditFormValues & { agreement_type: AgreementType }
    try {
      values = await createForm.validateFields()
    } catch {
      return
    }
    setSubmitting(true)
    try {
      const created = await createAgreement(
        values.agreement_type, values.title ?? '', values.content_md,
      )
      message.success(
        `${typeLabel[created.agreement_type] ?? created.agreement_type} v${created.version} 草稿已创建`,
      )
      closeModals()
      await load()
    } catch (err) {
      if (err instanceof Error) message.error(err.message)
    } finally {
      setSubmitting(false)
    }
  }

  const onEdit = async () => {
    if (!editing) return
    let values: EditFormValues
    try {
      values = await editForm.validateFields()
    } catch {
      return
    }
    setSubmitting(true)
    try {
      await updateAgreement(editing.id, {
        title: values.title ?? '',
        content_md: values.content_md,
      })
      message.success('草稿已保存')
      closeModals()
      await load()
    } catch (err) {
      if (err instanceof Error) message.error(err.message)
    } finally {
      setSubmitting(false)
    }
  }

  const onPublish = async () => {
    if (!publishing) return
    const { reason } = await publishForm.validateFields().catch(() => null) ?? {}
    setSubmitting(true)
    try {
      const published = await publishAgreement(publishing.id, reason ?? '')
      message.success(
        `${typeLabel[published.agreement_type as AgreementType] ?? ''} v${published.version} 已发布,端上立即可拉取`,
      )
      closeModals()
      await load()
    } catch (err) {
      if (err instanceof Error) message.error(err.message)
    } finally {
      setSubmitting(false)
    }
  }

  const onDelete = async (agreement: Agreement) => {
    try {
      await deleteAgreement(agreement.id, '')
      message.success(`v${agreement.version} 草稿已删除`)
      await load()
    } catch (err) {
      message.error(err instanceof Error ? err.message : '删除失败')
    }
  }

  const openEdit = (agreement: Agreement) => {
    setEditing(agreement)
    editForm.setFieldsValue({ title: agreement.title, content_md: agreement.content_md })
  }

  return (
    <Card>
      <div className="page-heading">
        <div>
          <Typography.Title level={3}>协议管理</Typography.Title>
          <Typography.Text type="secondary">
            5 类协议(用户服务协议 / 隐私政策 / 收集清单 / SDK 清单 / 权限说明)供桌面端、移动端
            登录页勾选与首启隐私门拉取。<strong>发布后立即生效且不可修改、不可删除</strong>,
            同类型旧版本自动退役;写错请创建新版本再发布。
          </Typography.Text>
        </div>
        <Space>
          <Button icon={<ReloadOutlined />} onClick={() => void load()}>刷新</Button>
          <Button type="primary" icon={<FileAddOutlined />} onClick={() => setCreating(true)}>新建版本</Button>
        </Space>
      </div>
      {error && <Alert type="error" showIcon message={error} style={{ marginBottom: 16 }} />}
      <Table<Agreement>
        rowKey="id"
        loading={loading}
        dataSource={rows}
        pagination={false}
        columns={[
          {
            title: '协议类型',
            dataIndex: 'agreement_type',
            key: 'type',
            render: (value: AgreementType) => typeLabel[value] ?? value,
          },
          {
            title: '版本',
            dataIndex: 'version',
            key: 'version',
            render: (value: number) => <Typography.Text strong>v{value}</Typography.Text>,
          },
          {
            title: '标题',
            dataIndex: 'title',
            key: 'title',
            ellipsis: true,
          },
          {
            title: '状态',
            dataIndex: 'status',
            key: 'status',
            render: (value: AgreementStatus) => (
              <Tag color={statusBadge[value].color}>{statusBadge[value].text}</Tag>
            ),
          },
          { title: '创建时间', key: 'created', render: (_, row) => time(row.created_ms) },
          { title: '发布时间', key: 'published', render: (_, row) => time(row.published_ms) },
          {
            title: '操作',
            key: 'action',
            render: (_, row) => (
              <Space size={4}>
                <Button size="small" icon={<EyeOutlined />} onClick={() => setViewing(row)}>
                  查看
                </Button>
                {row.status === 'draft' && (
                  <>
                    <Button size="small" type="primary" ghost onClick={() => openEdit(row)}>
                      编辑
                    </Button>
                    <Button size="small" type="primary" onClick={() => setPublishing(row)}>
                      发布
                    </Button>
                    <Popconfirm
                      title="删除后不可恢复,确认?"
                      onConfirm={() => void onDelete(row)}
                    >
                      <Button size="small" danger>删除</Button>
                    </Popconfirm>
                  </>
                )}
              </Space>
            ),
          },
        ]}
      />

      <Modal
        title="新建协议版本"
        open={creating}
        onOk={() => void onCreate()}
        onCancel={closeModals}
        okText="创建草稿"
        cancelText="取消"
        confirmLoading={submitting}
        cancelButtonProps={{ disabled: submitting }}
        width={880}
      >
        <Form form={createForm} layout="vertical">
          <Form.Item
            name="agreement_type"
            label="协议类型"
            rules={[{ required: true, message: '请选择协议类型' }]}
          >
            <Select options={AGREEMENT_TYPES} placeholder="选择 5 类协议之一" />
          </Form.Item>
          <Form.Item
            name="title"
            label="标题(选填,留空自动取正文首个一级标题)"
          >
            <Input placeholder="如:PomoFlow 隐私政策" maxLength={200} />
          </Form.Item>
          <Form.Item
            name="content_md"
            label="正文(Markdown;请勿使用 HTML 标签/图片/外链,渲染时会被转义)"
            rules={[{ required: true, message: '协议正文必填' }]}
          >
            <Input.TextArea
              rows={18}
              style={{ fontFamily: 'monospace', fontSize: 13 }}
              placeholder={'# PomoFlow 隐私政策\n\n## 一、信息收集\n\n| 场景 | 信息项 | ... |'}
            />
          </Form.Item>
        </Form>
      </Modal>

      <Modal
        title={editing ? `编辑草稿:${typeLabel[editing.agreement_type] ?? ''} v${editing.version}` : ''}
        open={editing !== null}
        onOk={() => void onEdit()}
        onCancel={closeModals}
        okText="保存"
        cancelText="取消"
        confirmLoading={submitting}
        cancelButtonProps={{ disabled: submitting }}
        width={880}
        forceRender
      >
        <Form form={editForm} layout="vertical">
          <Form.Item name="title" label="标题(留空自动取正文首个一级标题)">
            <Input maxLength={200} />
          </Form.Item>
          <Form.Item
            name="content_md"
            label="正文(Markdown;请勿使用 HTML 标签/图片/外链)"
            rules={[{ required: true, message: '协议正文必填' }]}
          >
            <Input.TextArea rows={18} style={{ fontFamily: 'monospace', fontSize: 13 }} />
          </Form.Item>
        </Form>
      </Modal>

      <Modal
        title={publishing ? `确认发布:${typeLabel[publishing.agreement_type] ?? ''} v${publishing.version}` : ''}
        open={publishing !== null}
        onOk={() => void onPublish()}
        onCancel={closeModals}
        okText="确认发布"
        cancelText="取消"
        confirmLoading={submitting}
        cancelButtonProps={{ disabled: submitting }}
        width={560}
      >
        <Alert
          type="warning"
          showIcon
          message="发布后立即生效且不可撤销"
          description={
            <>
              端上(桌面登录页 / 移动端首启门)将立刻拉到新版本;<strong>本版本不可再修改、
              不可删除</strong>;同类型当前已发布版本自动转为「已退役」。发布前请确认正文
              已填写运营主体、备案号等占位符。
            </>
          }
          style={{ marginBottom: 16 }}
        />
        <Form form={publishForm} layout="vertical">
          <Form.Item
            name="reason"
            label="发布原因(记入审计日志)"
            rules={[{ required: true, message: '请填写发布原因' }]}
          >
            <Input placeholder="如:商店提审合规版" maxLength={200} />
          </Form.Item>
        </Form>
      </Modal>

      <Drawer
        title={viewing ? `${typeLabel[viewing.agreement_type] ?? ''} v${viewing.version} 预览` : ''}
        open={viewing !== null}
        onClose={() => setViewing(null)}
        width={640}
        destroyOnHidden
      >
        {viewing && (
          // content_html 由自家 sync-server 渲染(raw HTML 事件流降级转义,
          // 见 agreement_handlers::render_markdown),预览安全
          <div className="agreement-preview" dangerouslySetInnerHTML={{ __html: viewing.content_html }} />
        )}
      </Drawer>
    </Card>
  )
}
