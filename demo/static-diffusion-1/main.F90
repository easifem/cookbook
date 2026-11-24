!> author: Vikas Sharma, Ph. D.
! date: 2026-11-25
! summary: Static diffusion demo
PROGRAM main
USE AbstractFE_Class, ONLY: AbstractFE_
USE AbstractMesh_Class, ONLY: AbstractMesh_
USE BaseType, ONLY: math => TypeMathOpt
USE BaseType, ONLY: ElemShapeData_
USE BaseType, ONLY: QuadraturePoint_
USE BaseType, ONLY: TypeDOFOpt
USE BaseType, ONLY: TypeFileOpt
USE BoundingBox_Method, ONLY: Reallocate
USE BoundingBox_Method, ONLY: Reallocate
USE BoundingBox_Method, ONLY: Reallocate
USE BoundingBox_Method, ONLY: Reallocate
USE BoundingBox_Method, ONLY: Reallocate
USE BoundingBox_Method, ONLY: Reallocate
USE DiffusionMatrix_Method, ONLY: DiffusionMatrix_
USE DiffusionMatrix_Method, ONLY: DiffusionMatrix_
USE Display_Method, ONLY: Display
USE ExceptionHandler_Class, ONLY: e
USE FEDOF_Class, ONLY: FEDOF_
USE FEDomain_Class, ONLY: FEDomain_
USE FEVariable_NodalVariableMethod, ONLY: NodalVariable
USE FieldOpt_Class, ONLY: TypeFieldOpt
USE GlobalData, ONLY: INT8
USE GlobalData, ONLY: I4B
USE GlobalData, ONLY: LGT
USE GlobalData, ONLY: DFP
USE LinSolver_Class, ONLY: LinSolver_
USE MatrixField_Class, ONLY: MatrixField_
USE ReallocateUtility, ONLY: Reallocate
USE ScalarField_Class, ONLY: ScalarField_
USE String_Class, ONLY: String
USE UserFunction_Class, ONLY: UserFunction_
USE VtkHDF5File_Class, ONLY: VtkHDF5File_
IMPLICIT NONE

CHARACTER(*), PARAMETER :: tomlFileName = "config.toml"
TYPE(FEDomain_) :: dom
CLASS(AbstractMesh_), POINTER :: cellMesh, boundaryMesh
CLASS(AbstractFE_), POINTER :: feptr, geofeptr
TYPE(FEDOF_), TARGET :: fedof, geofedof
TYPE(ScalarField_) :: sol, rhs, u0
INTEGER(I4B) :: nsd, iel, xij_nrow, xij_ncol, maxGeoCon, maxFeCon, &
                elemDiffMat_nrow, elemDiffMat_ncol, fecon_size, &
                totalDBCIndx, nPoints, nCells, points_nrow, points_ncol, &
                con_tsize, offsets_tsize, types_tsize, rawBuf_tsize, &
                vtkValue_tsize
LOGICAL(LGT) :: isok
TYPE(ElemShapeData_) :: elemsd, geoelemsd
TYPE(QuadraturePoint_) :: quad
TYPE(MatrixField_) :: tanmat
TYPE(UserFunction_)  :: bodySource
TYPE(LinSolver_) :: linSolver
TYPE(String) :: filename
TYPE(VtkHDF5File_) :: vtk
REAL(DFP), ALLOCATABLE :: points(:, :), refElemCoord(:, :), xij(:, :), &
                          elemCoord(:, :), elemDiffMat(:, :), rawBuf(:), &
                          vtkValue(:), nodalValue(:)
INTEGER(I4B), ALLOCATABLE :: connectivity(:), offsets(:), vtkindx(:), &
                             fecon(:), dbcIndx(:)
INTEGER(INT8), ALLOCATABLE :: types(:)

CALL e%SetQuietMode(math%yes)
CALL dom%ImportFromToml(filename=tomlFileName, tomlName="domain")

nsd = dom%GetNSD()

cellMesh => dom%GetMeshPointer(dim=nsd)
boundaryMesh => dom%GetMeshPointer(dim=nsd - 1)

CALL sol%ImportFromToml(fedof=fedof, geofedof=geofedof, dom=dom, &
                        filename=tomlFileName, tomlName="sol")

CALL bodySource%ImportFromToml(filename=tomlFileName, &
                               tomlName="bodySource")

CALL rhs%Initiate(sol)
CALL rhs%SetName("rhs")
CALL rhs%SetByFunction(func=bodySource)

CALL u0%Initiate(sol)
CALL u0%SetName("u0")

CALL tanmat%Initiate(sol)
CALL tanmat%SetName("tanmat")

! Create diffusion matrix
maxGeoCon = geofedof%GetMaxTotalConnectivity()
maxFeCon = fedof%GetMaxTotalConnectivity()
CALL Reallocate(xij, 3, maxGeoCon)
CALL Reallocate(elemDiffMat, maxFeCon, maxFeCon)
CALL Reallocate(fecon, maxFeCon)

elem_loop: DO iel = 1, cellMesh%GetTotalElements()
  isok = cellMesh%IsElementActive(globalElement=iel, islocal=math%yes)
  IF (.NOT. isok) CYCLE elem_loop

  CALL fedof%SetFE(globalElement=iel, islocal=math%yes)
  feptr => fedof%GetFEPointer(globalElement=iel, islocal=math%yes)

  CALL geofedof%SetFE(globalElement=iel, islocal=math%yes)
  geofeptr => geofedof%GetFEPointer(globalElement=iel, islocal=math%yes)

  CALL cellMesh%GetNodeCoord(nodeCoord=xij, globalElement=iel, &
                             islocal=math%yes, &
                             nrow=xij_nrow, ncol=xij_ncol)

  CALL feptr%GetGlobalElemShapeData2(geofeptr=geofeptr, elemsd=elemsd, &
                                     geoelemsd=geoelemsd, &
                                     xij=xij, quad=quad)

  CALL DiffusionMatrix_(test=elemsd, trial=elemsd, ans=elemDiffMat, &
                        nrow=elemDiffMat_nrow, ncol=elemDiffMat_ncol)

  CALL fedof%GetConnectivity_(ans=fecon, tsize=fecon_size, opt="A", &
                              globalElement=iel, islocal=math%yes)

  CALL tanmat%Set(globalNode=fecon, islocal=math%yes, &
                  VALUE=elemDiffMat(1:elemDiffMat_nrow, 1:elemDiffMat_ncol), &
                  storageFMT=TypeDOFOpt%storageFormatDOF, &
                  scale=math%one, addContribution=math%yes)
END DO elem_loop

totalDBCIndx = sol%GetTotalDirichletBCIndex()
CALL Reallocate(dbcIndx, totalDBCIndx)
CALL sol%GetDirichletBCIndex_(ans=dbcIndx, tsize=totalDBCIndx)
CALL sol%ApplyDirichletBC()

CALL tanmat%ApplyDirichletBC(dbcPtrs=dbcIndx)
CALL tanmat%ApplyDirichletBCtoRHS(x=sol, y=rhs, &
                                  scale=math%minus_one, &
                                  addContribution=math%yes)
CALL rhs%ApplyDirichletBC(dbc=sol%dbc)

CALL linSolver%ImportFromToml(filename=tomlFileName, tomlName="linSolver")
CALL linSolver%Set(tanmat)
CALL linSolver%Solve(rhs=rhs, sol=sol)

nPoints = fedof%GetSumElemTotalDOF()
nCells = fedof%GetTotalActiveCells()

CALL Reallocate(points, 3, nPoints)
CALL Reallocate(connectivity, nPoints)
CALL Reallocate(offsets, nCells + 1)
CALL Reallocate(types, nCells)
CALL Reallocate(refElemCoord, 3, maxFeCon)
CALL Reallocate(xij, 4, maxFeCon)
CALL Reallocate(elemCoord, 3, maxGeoCon)
CALL Reallocate(vtkindx, maxFeCon)

CALL sol%GetVtkUnstructuredGridData( &
  points=points, connectivity=connectivity, offsets=offsets, &
  types=types, refElemCoord=refElemCoord, xij=xij, &
  elemCoord=elemCoord, vtkindx=vtkindx, points_nrow=points_nrow, &
  points_ncol=points_ncol, con_tsize=con_tsize, &
  offsets_tsize=offsets_tsize, types_tsize=types_tsize)

filename = "results.vtkhdf"

CALL vtk%InitiateVTKHDF5(filename=filename%Chars(), &
                         mode=TypeFileOpt%new, &
                         vtkType="UnstructuredGrid", &
                         isTransient=math%no)

CALL vtk%WriteUnstructuredGrid( &
  points=points(1:points_nrow, 1:points_ncol), &
  connectivity=connectivity(1:con_tsize), &
  offsets=offsets(1:offsets_tsize), types=types(1:types_tsize))

CALL Reallocate(vtkValue, nPoints)
CALL Reallocate(nodalValue, maxFeCon)
CALL sol%GetVtkUnstructuredValue(VALUE=vtkValue, tsize=vtkValue_tsize, &
                                 refElemCoord=refElemCoord, xij=xij, &
                                 nodalValue=nodalValue, fecon=fecon)
CALL vtk%WritePointData(NAME=u0%GetName(), VALUE=vtkValue(1:vtkValue_tsize))

DEALLOCATE (points, connectivity, offsets, types, refElemCoord, xij, &
            elemCoord, vtkindx)
filename = ""

CALL vtk%DEALLOCATE()
CALL dom%DEALLOCATE()
CALL fedof%DEALLOCATE()
CALL geofedof%DEALLOCATE()
CALL sol%DEALLOCATE()
CALL rhs%DEALLOCATE()
CALL u0%DEALLOCATE()
END PROGRAM main
