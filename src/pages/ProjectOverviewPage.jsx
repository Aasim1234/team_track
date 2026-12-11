import { useState, useEffect } from 'react'
import { useParams } from 'react-router-dom'
import { ListChecks, FolderTree, Users } from 'lucide-react'
import { supabase } from '../lib/supabaseClient'
import ProjectSidebar from '../components/ProjectSidebar'
import AppHeader from '../components/AppHeader'
import StatCard from '../components/ui/StatCard'
import ProjectMembersCard from '../components/ProjectMembersCard'
import { useAuth } from '../hooks/useAuth'
import { usePermissions } from '../hooks/usePermissions'

export default function ProjectOverviewPage() {
  const { id } = useParams()
  const [project, setProject] = useState(null)
  const [suiteCount, setSuiteCount] = useState(0)
  const [sectionCount, setSectionCount] = useState(0)
  const [caseCount, setCaseCount] = useState(0)
  const [members, setMembers] = useState([])
  const [roleNames, setRoleNames] = useState({})
  const [myProjectRole, setMyProjectRole] = useState(null)
  const [loading, setLoading] = useState(true)
  const { user } = useAuth()
  const { can } = usePermissions()
  // Whoever runs this project may change who is on it; so may an app Admin.
  // The database enforces exactly the same rule.
  const canManageMembers = myProjectRole === 'admin' || can('users.add')

  const fetchData = async () => {
      setLoading(true)
      const [{ data: proj }, { count: suites }, { count: sections }, { count: cases }, { data: memberRows }, { data: roleRows }] =
        await Promise.all([
          supabase.from('projects').select('*').eq('id', id).single(),
          supabase.from('test_suites').select('id', { count: 'exact', head: true }).eq('project_id', id),
          supabase.from('sections').select('id', { count: 'exact', head: true }).eq('project_id', id),
          supabase.from('test_cases').select('id', { count: 'exact', head: true }).eq('project_id', id),
          supabase.from('project_members').select('user_id, role, profiles(name, email, role_id)').eq('project_id', id),
          supabase.from('roles').select('id, name'),
        ])
      setProject(proj)
      setSuiteCount(suites || 0)
      setSectionCount(sections || 0)
      setCaseCount(cases || 0)
      setMembers(memberRows || [])
      setRoleNames(Object.fromEntries((roleRows || []).map((r) => [r.id, r.name])))
      setMyProjectRole((memberRows || []).find((m) => m.user_id === user?.id)?.role ?? null)
      setLoading(false)
  }

  useEffect(() => { fetchData() }, [id, user?.id])

  if (loading || !project) {
    return (
      <div className="min-h-screen bg-gray-900 text-white flex">
        <ProjectSidebar />
        <div className="flex-1 min-w-0 p-6 animate-pulse">
          <div className="h-8 w-64 bg-gray-800 rounded-lg mb-3" />
          <div className="h-4 w-96 bg-gray-800 rounded-lg mb-8" />
          <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
            {[0, 1, 2, 3].map((i) => <div key={i} className="h-16 bg-gray-800 rounded-lg" />)}
          </div>
        </div>
      </div>
    )
  }

  return (
    <div className="min-h-screen bg-gray-900 text-white flex">
      <ProjectSidebar />
      <div className="flex-1 min-w-0">
        <AppHeader
          breadcrumb={[{ label: 'Projects', to: '/dashboard' }, { label: project.name }]}
        />

        <div className="p-6 md:p-8 max-w-6xl mx-auto">
          <div className="mb-6">
            <div className="flex items-center gap-3">
              <h2 className="text-2xl font-bold tracking-tight">{project.name}</h2>
              <span className="text-[11px] font-bold bg-blue-50 text-blue-600 px-2 py-1 rounded-md tracking-wide">
                {project.key}
              </span>
            </div>
            {project.description && <p className="text-sm text-gray-400 mt-1">{project.description}</p>}
          </div>

          <div className="grid grid-cols-2 lg:grid-cols-4 gap-3 mb-6">
            <StatCard icon={FolderTree} label="Test suites" value={suiteCount} tint="bg-blue-50 text-blue-600" />
            <StatCard icon={FolderTree} label="Sections" value={sectionCount} tint="bg-orange-50 text-orange-600" />
            <StatCard icon={ListChecks} label="Test cases" value={caseCount} tint="bg-green-50 text-green-600" />
            <StatCard icon={Users} label="Members" value={members.length} tint="bg-gray-100 text-gray-600" />
          </div>

          {/* Reserved for the most recently created Test Plans (newest first by
              their creation time, each opening its plan). Deliberately not
              connected to test cases, assignments or To-Do. Empty until then. */}
          <div className="bg-gray-800 border border-gray-600 rounded-lg p-5 mb-6">
            <p className="text-[13px] font-semibold text-white mb-3">Recently added test cases in test plan</p>
            <p className="px-2.5 py-2 text-[13px] text-gray-500">No recently added test cases in test plan.</p>
          </div>

          <ProjectMembersCard
            projectId={id}
            members={members}
            roleNames={roleNames}
            canManage={canManageMembers}
            currentUserId={user?.id}
            onChanged={fetchData}
          />
        </div>
      </div>
    </div>
  )
}
