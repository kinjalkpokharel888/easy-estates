import { supabase } from '../../lib/supabase'

export default async function TestPage() {
  const { error } = await supabase.from('agencies').select('*')
  return <p>{error ? `Error: ${error.message}` : 'Connected to Supabase'}</p>
}
