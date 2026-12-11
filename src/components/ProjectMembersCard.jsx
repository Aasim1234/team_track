import { useState } from 'react'
import { UserPlus, Users, X } from 'lucide-react'
import { supabase } from '../lib/supabaseClient'
import EnterpriseTable from './ui/EnterpriseTable'
import EmptyState from './ui/EmptyState'
import Modal from './ui/Modal'
import FormField, { inputClass } from './ui/FormField'
import PrimaryButton from './ui/Button'
import { useToast } from './ui/Toast'

// Who is on a project, and — for whoever runs that project — adding and
// removing them. The database decides both: add_project_member() and
// remove_project_member() refuse anyone who is not this project's admin, so
// nothing here is the only thing standing in the way.

const PROJECT_ROLES = [
  { value: 'tester', label: 'Tester' },
  { value: 'lead', label: 'Lead' },
  { value: 'admin', label: 'Admin — can add and remove members' },
]

export default function ProjectMembersCard({ projectId, members, roleNames, canManage, currentUserId, onChanged }) {
  const toast = useToast()
  const [showAdd, setShowAdd] = useState(false)
  const [email, setEmail] = useState('')
  const [role, setRole] = useState('tester')
  const [busy, setBusy] = useState(false)

  const add = async (e) => {
    e.preventDefault()
    if (busy) return
    setBusy(true)
    const { data, error } = await supabase.rpc('add_project_member', {
      p_project_id: projectId,
      p_email: email.trim(),
      p_role: role,
    })
    setBusy(false)
    if (error) { toast.error(error.message); return }
    toast.success(`${data.name} can now work on ${data.project}`)
    setEmail('')
    setRole('tester')
    setShowAdd(false)
    onChanged()
  }

  const remove = async (member) => {
    const name = member.profiles?.name || member.profiles?.email || 'this person'
    if (!window.confirm(`Remove ${name} from this project? Their account and anything they recorded stay as they are.`)) return
    const { data, error } = await supabase.rpc('remove_project_member', {
      p_project_id: projectId,
      p_user_id: member.user_id,
    })
    if (error) { toast.error(error.message); return }
    toast.success(`${data.name} no longer has access to this project`)
    onChanged()
  }

  const columns = [
    {
      key: 'name',
      label: 'Name',
      render: (m) => (
        <div className="flex items-center gap-2">
          <span className="w-6 h-6 rounded-full bg-blue-50 text-blue-600 flex items-center justify-center text-[10px] font-bold flex-shrink-0">
            {m.profiles?.name?.slice(0, 2).toUpperCase() || '?'}
          </span>
          <span className="text-white">{m.profiles?.name}</span>
          {m.user_id === currentUserId && <span className="text-[11px] text-gray-500">you</span>}
        </div>
      ),
    },
    { key: 'email', label: 'Email', render: (m) => m.profiles?.email || '—' },
    { key: 'role', label: 'Role', render: (m) => <span className="text-[12px] font-medium text-gray-300">{roleNames[m.profiles?.role_id] || '—'}</span> },
    {
      key: 'project_role',
      label: 'On this project',
      render: (m) => <span className="text-[12px] text-gray-400">{PROJECT_ROLES.find((r) => r.value === m.role)?.label.split(' —')[0] || 'Tester'}</span>,
    },
  ]

  if (canManage) {
    columns.push({
      key: 'actions',
      label: '',
      width: '60px',
      render: (m) => (
        <button
          onClick={() => remove(m)}
          title="Remove from this project"
          aria-label={`Remove ${m.profiles?.name || 'this person'} from this project`}
          className="text-gray-500 hover:text-red-500"
        >
          <X size={14} />
        </button>
      ),
    })
  }

  return (
    <div>
      <div className="flex items-center justify-between mb-3">
        <p className="text-[13px] font-semibold text-white">Project members</p>
        {canManage && (
          <button
            onClick={() => setShowAdd(true)}
            className="flex items-center gap-1.5 bg-blue-500 hover:bg-blue-400 px-2.5 py-1 rounded-md text-[12px] font-semibold text-white"
          >
            <UserPlus size={13} /> Add member
          </button>
        )}
      </div>

      <EnterpriseTable
        rows={members}
        rowKey={(m) => m.user_id}
        emptyState={(
          <EmptyState
            icon={Users}
            title="No members yet"
            description={canManage
              ? 'Add a teammate by their email address to let them work on this project.'
              : 'Only an Admin can add people to this project.'}
          />
        )}
        columns={columns}
      />

      <Modal open={showAdd} onClose={() => setShowAdd(false)} title="Add a member">
        <form onSubmit={add} className="space-y-3.5">
          <FormField
            label="Email address"
            required
            hint="They need an account here already — this adds them to this project only."
          >
            <input
              type="email"
              value={email}
              onChange={(e) => setEmail(e.target.value)}
              required
              autoFocus
              placeholder="name@company.com"
              className={inputClass}
            />
          </FormField>
          <FormField label="On this project">
            <select value={role} onChange={(e) => setRole(e.target.value)} className={inputClass}>
              {PROJECT_ROLES.map((r) => <option key={r.value} value={r.value}>{r.label}</option>)}
            </select>
          </FormField>
          <PrimaryButton type="submit" disabled={busy || !email.trim()}>
            {busy ? 'Adding…' : 'Add member'}
          </PrimaryButton>
        </form>
      </Modal>
    </div>
  )
}
