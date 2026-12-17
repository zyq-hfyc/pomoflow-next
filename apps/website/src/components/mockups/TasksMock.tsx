/**
 * 展示带用 · 任务与项目管理模型(纯装饰)。
 * 结构参照桌面端 TasksPage:项目侧栏(三层嵌套)+ 任务行(勾选/子任务缩进/标签)。
 */
export function TasksMock() {
  return (
    <div className="mk-window mk-tasks" aria-hidden="true">
      <div className="mk-window-bar">
        <i className="mk-dot" />
        <i className="mk-dot" />
        <i className="mk-dot" />
        <span className="mk-window-title">PomoFlow · 任务</span>
      </div>
      <div className="mk-window-body mk-tasks-body">
        <div className="mk-tasks-side">
          <div className="mk-side-group">项目</div>
          <div className="mk-proj on"><i style={{ background: 'var(--accent-500)' }} />工作</div>
          <div className="mk-proj lv2"><i style={{ background: 'var(--accent-300)' }} />发布计划</div>
          <div className="mk-proj lv3"><i style={{ background: 'var(--accent-200)' }} />官网改版</div>
          <div className="mk-proj"><i style={{ background: 'var(--sage-500)' }} />学习</div>
          <div className="mk-proj"><i style={{ background: 'var(--info)' }} />生活</div>
          <div className="mk-side-group">标签</div>
          <div className="mk-tag-row"><span className="mk-tag">重要</span><span className="mk-tag sage">长期</span></div>
        </div>
        <div className="mk-tasks-list">
          <div className="mk-task-row">
            <i className="mk-check on" />
            <div className="mk-task-row-main">
              <b>官网首页改版</b>
              <span className="mk-task-meta">官网改版 · 3/5 番茄</span>
            </div>
            <span className="mk-tag">重要</span>
          </div>
          <div className="mk-task-row sub">
            <i className="mk-check" />
            <div className="mk-task-row-main">
              <b>Hero 区界面模型</b>
              <span className="mk-task-meta">子任务 · 今天</span>
            </div>
          </div>
          <div className="mk-task-row sub">
            <i className="mk-check" />
            <div className="mk-task-row-main">
              <b>下载区视觉回归</b>
              <span className="mk-task-meta">子任务 · 今天</span>
            </div>
          </div>
          <div className="mk-task-row">
            <i className="mk-check" />
            <div className="mk-task-row-main">
              <b>每周复盘</b>
              <span className="mk-task-meta">重复 · 每周五</span>
            </div>
            <span className="mk-tag sage">长期</span>
          </div>
          <div className="mk-task-row done">
            <i className="mk-check done" />
            <div className="mk-task-row-main">
              <b>发布 v0.2.2</b>
              <span className="mk-task-meta">已于周一完成</span>
            </div>
          </div>
        </div>
      </div>
    </div>
  )
}
