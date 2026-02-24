open Import
open Memo.O

let entry_suffix = ".cc_entry"

let dirs_with_c_files ctx =
  let build_dir = Context.build_dir ctx in
  let+ dune_files = Dune_load.dune_files (Context.name ctx) in
  Dune_file.fold_static_stanzas dune_files ~init:[] ~f:(fun dune_file stanza acc ->
    let dir = Path.Build.append_source build_dir (Dune_file.dir dune_file) in
    let has_foreign =
      match Stanza.repr stanza with
      | Library.T lib -> Buildable.has_foreign_stubs lib.buildable
      | Executables.T exes -> Buildable.has_foreign_stubs exes.buildable
      | _ -> false
    in
    if has_foreign then dir :: acc else acc)
;;

let project_rule sctx project =
  let ctx = Super_context.context sctx in
  let build_dir = Context.build_dir ctx in
  let project_build_dir =
    Path.Build.append_source build_dir (Dune_project.root project)
  in
  let target = Path.Build.relative project_build_dir "compile_commands.json" in
  let content =
    let open Action_builder.O in
    let* dirs = Action_builder.of_memo (dirs_with_c_files ctx) in
    let* entry_path_lists =
      Action_builder.all
        (List.map dirs ~f:(fun dir ->
           let selector =
             File_selector.of_glob
               ~dir:(Path.build dir)
               (Glob.of_string ("*" ^ entry_suffix))
           in
           let+ names = Action_builder.paths_matching ~loc:Loc.none selector in
           Filename_set.to_list names))
    in
    let all_paths = List.concat entry_path_lists in
    let+ entries =
      Action_builder.all (List.map all_paths ~f:Action_builder.contents)
    in
    "[" ^ String.concat ~sep:",\n" entries ^ "]\n"
  in
  let* () =
    Super_context.add_rule
      sctx
      ~dir:project_build_dir
      (Action_builder.write_file_dyn target content)
  in
  let alias_dep = Action_builder.path (Path.build target) in
  let* () =
    Rules.Produce.Alias.add_deps
      (Alias.make Alias0.compile_commands ~dir:project_build_dir)
      alias_dep
  in
  Rules.Produce.Alias.add_deps
    (Alias.make Alias0.default ~dir:project_build_dir)
    alias_dep
;;
