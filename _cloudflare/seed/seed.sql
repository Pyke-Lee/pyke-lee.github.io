INSERT OR IGNORE INTO pages (path, title, source, meta, html, published, sort) VALUES ('/directx/personal/tribes_of_midgard/', 'Tribes of Midgard 모작 (DirectX11)', '---
title: Tribes of Midgard 모작 (DirectX11)
menu: Tribes of Midgard 모작
thumbnail: /media/thumbnails/tribes_of_midgard.webp
subtitle: DirectX11 프레임워크 기반 탑다운 로그라이크
youtube_id: TwHdZhRl3bs
period: 2024.09 ~ 2024.11 (약 3개월)
members: 1인 개발
role: 전체 (엔진 프레임워크, 클라이언트 로직, 셰이더 등)
tech: [C++, DirectX11, FMOD, HLSL]
github: https://github.com/Pyke-Lee/Personal-Portfolio
---

## 프로젝트 개요

탑다운 로그라이크 액션 게임 Tribes of Midgard를 모작한 개인 프로젝트입니다.
상용 엔진 없이 DirectX11을 직접 다루는 자체 프레임워크를 만들고, 그 위에 게임 로직을 구현하는 것을 목표로 했습니다.
프로젝트는 재사용 가능한 **Engine 정적 라이브러리**와 실제 게임을 구현한 **Client**로 나뉩니다.

## 아키텍처

엔진은 레벨(Level) → 레이어(Layer) → 게임오브젝트(GameObject) → 컴포넌트(Component)로 이어지는 계층 구조입니다.

- **GameInstance** — 엔진의 모든 매니저에 접근하는 단일 진입점(퍼사드)
- **GameObject_Manager** — 프로토타입 등록·복제, 레이어별 오브젝트 관리 및 갱신
- **Component_Manager** — 레벨 단위로 컴포넌트 프로토타입을 보관·복제
- **Renderer** — 렌더 그룹별로 오브젝트를 모아 디퍼드 렌더링 파이프라인 실행
- **Input_Device** — DirectInput 기반 키보드·마우스 상태 관리

모든 엔진 객체는 참조 카운팅 기반의 `CBase`를 상속받으며, `Safe_AddRef` / `Safe_Release`로 수명을 관리합니다.

## 엔진 프레임워크

### 게임오브젝트 기반 구조

모든 게임 오브젝트는 추상 클래스 `CGameObject`를 상속받습니다.
`CGameObject`는 Transform 컴포넌트를 기본으로 가지며, 그 밖의 컴포넌트(Shader, Model, Collider 등)는 `m_Components` 맵에서 이름으로 관리합니다.
`Clone`을 순수 가상 함수로 두고, 프로토타입 인스턴스를 복제해 실제 오브젝트를 생성합니다.

<details class="code-block">
<summary>GameObject.h <span class="file-badge">게임오브젝트 기반 클래스</span></summary>

```cpp
#pragma once
#include "Transform.h"
#include "Renderer.h"

BEGIN(Engine)

class ENGINE_DLL CGameObject abstract : public CBase {
public:
struct GAMEOBJECT_DESC {
_float fCullingRange = { 1.f };
};

protected:
explicit CGameObject(ID3D11Device* pDevice, ID3D11DeviceContext* pContext);
explicit CGameObject(const CGameObject& rhs);
virtual ~CGameObject() = default;

public:
class CTransform*							Get_Transform() { return m_pTransformCom; }

public:
virtual void								Set_Dead(const _bool& bDead) { m_bDead = bDead; }

public:
virtual _bool								IsDead() { return m_bDead; }
virtual class CComponent*					Find_Component(const _wstring& strComponentTag, _int iPartObjID = -1);

public:
virtual HRESULT								Priority_Update_GameObject(const _float& fTimeDelta);
virtual HRESULT								Update_GameObject(const _float& fTimeDelta);
virtual HRESULT								Late_Update_GameObject(const _float& fTimeDelta);
virtual HRESULT								Render_GameObject();
virtual HRESULT								Render_GameObject_Height() { return S_OK; }
virtual HRESULT								Render_GameObject_Shadow() { return S_OK; }

public:
virtual CGameObject*						Clone(void* pArg) PURE;
virtual void								Free() override;

protected:
virtual HRESULT								Initialize_Prototype();
virtual HRESULT								Initialize_GameObject(void* pArg);

protected:
HRESULT										Add_Component(_uint iLevelIndex, const _wstring& strProtoTag, const _wstring& strComponentTag, class CComponent** ppOut, void* pArg = nullptr);

protected:
ID3D11Device*								m_pDevice = { nullptr };
ID3D11DeviceContext*						m_pContext = { nullptr };

	class CGameInstance*						m_pGameInstance = { nullptr };
	class CTransform*							m_pTransformCom = { nullptr };

	map<const _wstring, class CComponent*>		m_Components;

	CRenderer::RENDERGROUP						m_eRenderGroup = { CRenderer::RENDER_END };

	_bool										m_bDead = { false };

	_float										m_fCullingRange = { 1.f };
};

END
```

</details>

`Add_Component`는 GameInstance를 통해 컴포넌트 프로토타입의 복제본을 받아 오고, 태그가 중복되지 않으면 `m_Components`에 등록한 뒤 참조 카운트를 올립니다.
`Free`에서는 보유한 컴포넌트를 모두 `Safe_Release`로 해제해 메모리 누수를 막습니다.

<details class="code-block">
<summary>GameObject.cpp <span class="file-badge">컴포넌트 관리 구현</span></summary>

```cpp
#include "GameObject.h"
#include "GameInstance.h"

CGameObject::CGameObject(ID3D11Device* pDevice, ID3D11DeviceContext* pContext) {
m_pDevice = pDevice;
Safe_AddRef(m_pDevice);

	m_pContext = pContext;
	Safe_AddRef(m_pContext);

	m_pGameInstance = CGameInstance::Get_Instance();
	Safe_AddRef(m_pGameInstance);
}

CGameObject::CGameObject(const CGameObject& rhs) {
m_pDevice = rhs.m_pDevice;
Safe_AddRef(m_pDevice);

	m_pContext = rhs.m_pContext;
	Safe_AddRef(m_pContext);

	m_pGameInstance = rhs.m_pGameInstance;
	Safe_AddRef(m_pGameInstance);

	m_fCullingRange = rhs.m_fCullingRange;
}

HRESULT CGameObject::Priority_Update_GameObject(const _float& fTimeDelta) {
return S_OK;
}

HRESULT CGameObject::Update_GameObject(const _float& fTimeDelta) {
return S_OK;
}

HRESULT CGameObject::Late_Update_GameObject(const _float& fTimeDelta) {
return S_OK;
}

HRESULT CGameObject::Render_GameObject() {
return S_OK;
}

void CGameObject::Free() {
Safe_Release(m_pTransformCom);

	for (auto& MyPair : m_Components) { Safe_Release(MyPair.second); }
	m_Components.clear();

	Safe_Release(m_pGameInstance);
	Safe_Release(m_pContext);
	Safe_Release(m_pDevice);
}

HRESULT CGameObject::Initialize_Prototype() {
return S_OK;
}

HRESULT CGameObject::Initialize_GameObject(void* pArg) {
m_pTransformCom = CTransform::Create(m_pDevice, m_pContext, pArg);
NULL_CHECK_RETURN(m_pTransformCom, L"Variable is Null : CGameObject\nm_pTransformCom", E_FAIL);
m_Components.emplace(g_strTransformTag, m_pTransformCom);
Safe_AddRef(m_pTransformCom);

	if (pArg) {
		GAMEOBJECT_DESC* pDesc = static_cast<GAMEOBJECT_DESC*>(pArg);
		if (pDesc->fCullingRange > 0.f) { m_fCullingRange = pDesc->fCullingRange; }
	}

	return S_OK;
}

HRESULT CGameObject::Add_Component(_uint iLevelIndex, const _wstring& strProtoTag, const _wstring& strComponentTag, CComponent** ppOut, void* pArg) {
CComponent* pComponent = m_pGameInstance->Clone_Prototype(iLevelIndex, strProtoTag, pArg);
NULL_CHECK_RETURN(pComponent, L"Variable is Null : CGameObject::Add_Component\npComponent", E_FAIL);

	if (Find_Component(strComponentTag)) { return E_FAIL; }

	m_Components.emplace(strComponentTag, pComponent);
	*ppOut = pComponent;
	Safe_AddRef(pComponent);

	return S_OK;
}

CComponent* CGameObject::Find_Component(const _wstring& strComponentTag, _int iPartObjID) {
auto iter = m_Components.find(strComponentTag);

	if (iter == m_Components.end()) { return nullptr; }

	return iter->second;
}
```

</details>

### 프로토타입 패턴

오브젝트 생성 비용을 줄이기 위해 프로토타입 패턴을 사용했습니다.
레벨을 로딩할 때 각 오브젝트의 원본(프로토타입)을 태그와 함께 등록해 두고, 실제로 배치할 때는 `Clone_Prototype`으로 복제본을 만들어 레이어에 추가합니다.
`Add_GameObject_To_Layer`는 프로토타입을 복제한 뒤, 대상 레이어가 없으면 새로 만들어 등록하고 있으면 기존 레이어에 추가합니다.

<details class="code-block">
<summary>GameObject_Manager.cpp <span class="file-badge">프로토타입 등록·복제·레이어 관리</span></summary>

```cpp
#include "GameObject_Manager.h"
#include "GameObject.h"
#include "Layer.h"

HRESULT CGameObject_Manager::Add_Prototype(const _wstring& strProtoTag, CGameObject* pProto) {
if (Find_Prototype(strProtoTag)) { return E_FAIL; }

	m_Prototypes.emplace(strProtoTag, pProto);

	return S_OK;
}

CGameObject* CGameObject_Manager::Clone_Prototype(const _wstring& strProtoTag, void* pArg) {
CGameObject* pProto = Find_Prototype(strProtoTag);
NULL_CHECK_RETURN(pProto, L"Variable is Null : CGameObject_Manager::Add_GameObject_To_Layer\npProto", nullptr);

	CGameObject* pGameObject = pProto->Clone(pArg);
	NULL_CHECK_RETURN(pProto, L"Variable is Null : CGameObject_Manager::Add_GameObject_To_Layer\npGameObject", nullptr);

	return pGameObject;
}

CGameObject* CGameObject_Manager::Add_GameObject_To_Layer(_uint iLevelIndex, const _wstring& strLayerTag, const _wstring& strProtoTag, void* pArg) {
CGameObject* pProto = Find_Prototype(strProtoTag);
NULL_CHECK_RETURN(pProto, L"Variable is Null : CGameObject_Manager::Add_GameObject_To_Layer\npProto", nullptr);

	CGameObject* pGameObject = pProto->Clone(pArg);
	NULL_CHECK_RETURN(pProto, L"Variable is Null : CGameObject_Manager::Add_GameObject_To_Layer\npGameObject", nullptr);

	CLayer* pLayer = Find_Layer(iLevelIndex, strLayerTag);

	if (!pLayer) {
		pLayer = CLayer::Create();
		if (!pLayer) { MSG_BOX(L"Variable is Null : CGameObject_Manager::Add_GameObject_To_Layer\npLayer"); Safe_Release(pGameObject); return nullptr; }

		pLayer->Add_GameObject(pGameObject);
		m_pLayers[iLevelIndex].emplace(strLayerTag, pLayer);
	}
	else { pLayer->Add_GameObject(pGameObject); }

	return pGameObject;
}

HRESULT CGameObject_Manager::Clear_LayerByLevel(_uint iLevelIndex) {
if (iLevelIndex >= m_iNumLevels || iLevelIndex < 0) { return E_FAIL; }

	for (auto& MyPair : m_pLayers[iLevelIndex]) { Safe_Release(MyPair.second); }
	m_pLayers[iLevelIndex].clear();

	return S_OK;
}

void CGameObject_Manager::Priority_Update_GameObject(const _float& fTimeDelta) {
for (size_t i = 0; i < m_iNumLevels; ++i) { for (auto& MyPair : m_pLayers[i]) { if (MyPair.second) { MyPair.second->Priority_Update_GameObject(fTimeDelta); } } }
}

void CGameObject_Manager::Update_GameObject(const _float& fTimeDelta) {
for (size_t i = 0; i < m_iNumLevels; ++i) { for (auto& MyPair : m_pLayers[i]) { if (MyPair.second) { MyPair.second->Update_GameObject(fTimeDelta); } } }
}

void CGameObject_Manager::Late_Update_GameObject(const _float& fTimeDelta) {
for (size_t i = 0; i < m_iNumLevels; ++i) { for (auto& MyPair : m_pLayers[i]) { if (MyPair.second) { MyPair.second->Late_Update_GameObject(fTimeDelta); } } }
}

CGameObject_Manager* CGameObject_Manager::Create(_uint iNumLevels) {
CGameObject_Manager* pInstance = new CGameObject_Manager();

	FAILED_CHECK_RELEASE(pInstance->Initialize_GameObject_Manager(iNumLevels), pInstance, L"Failed to Create : CGameObject_Manager");

	return pInstance;
}

void CGameObject_Manager::Free() {
for (size_t i = 0; i < m_iNumLevels; ++i) { for (auto& MyPair : m_pLayers[i]) { Safe_Release(MyPair.second); } m_pLayers[i].clear(); }
Safe_Delete_Array(m_pLayers);

	for (auto& MyPair : m_Prototypes) { Safe_Release(MyPair.second); }
	m_Prototypes.clear();
}

HRESULT CGameObject_Manager::Initialize_GameObject_Manager(_uint iNumLevels) {
if (m_pLayers) { return E_FAIL; }

	m_iNumLevels = iNumLevels;
	m_pLayers = new LAYERS[m_iNumLevels];

	return S_OK;
}

CGameObject* CGameObject_Manager::Find_Prototype(const _wstring& strProtoTag) {
auto iter = m_Prototypes.find(strProtoTag);

	if (iter == m_Prototypes.end()) { return nullptr; }

	return iter->second;
}

CComponent* CGameObject_Manager::Get_Component(_uint iLevelIndex, const _wstring& strLayerTag, const _wstring& strComponentTag, _uint iIndex, _int iPartObjID) {
CLayer* pLayer = Find_Layer(iLevelIndex, strLayerTag);
NULL_CHECK_RETURN(pLayer, L"Variable is Null : pLayer", nullptr);

	return pLayer->Get_Component(strComponentTag, iIndex, iPartObjID);
}

CGameObject* CGameObject_Manager::Find_GameObject(_uint iLevelIndex, const _wstring& strLayerTag, _uint iIndex) {
if (iLevelIndex >= m_iNumLevels || iLevelIndex < 0) { return nullptr; }

	auto iter = m_pLayers[iLevelIndex].find(strLayerTag);

	if (iter == m_pLayers[iLevelIndex].end()) { return nullptr; }

	return iter->second->Find_GameObject(iIndex);
}

CLayer* CGameObject_Manager::Find_Layer(_uint iLevelIndex, const _wstring& strLayerTag) {
if (iLevelIndex >= m_iNumLevels || iLevelIndex < 0) { return nullptr; }

	auto iter = m_pLayers[iLevelIndex].find(strLayerTag);

	if (iter == m_pLayers[iLevelIndex].end()) { return nullptr; }

	return iter->second;
}
```

</details>

## 플레이어 시스템

### 상태·방향 비트플래그와 입력 처리

플레이어의 상태(`STATE`)와 방향(`DIRECT`)을 비트플래그로 정의해, 여러 상태를 동시에 표현하고 방향키 조합으로 8방향 회전을 처리합니다.
`Key_Input`은 DirectInput 입력 상태를 읽어 이동·구르기·무기 교체·공격 콤보를 처리합니다.
좌클릭을 연타하면 3단 콤보(`STATE_ATTACK_0` → `1` → `2`)가 이어지고, 우클릭은 스페셜 게이지를 소모하는 특수 공격입니다.
방향키 조합에 따라 `Turn_RotationY`로 캐릭터를 해당 각도로 회전시킵니다.

<details class="code-block">
<summary>Player.h <span class="file-badge">플레이어 클래스 구조</span></summary>

```cpp
#pragma once
#include "Client_Define.h"
#include "Entity.h"

BEGIN(Engine)
class CCollider;
END

BEGIN(Client)

class CPlayer final : public CEntity {
public:
enum PARTID { PART_BODY, PART_TOOL, PART_SUB, PART_SPECIAL, PART_HELMET, PART_CHEST, PART_GLOVES, PART_PANTS, PART_SHOES, PART_EFFECT, PART_END };

	enum STATE { STATE_IDLE					= 0x00000001,
				 STATE_WALK					= 0x00000002,
				 STATE_ROLLING				= 0x00000004,
				 STATE_COLLECT_AXE			= 0x00000008,
				 STATE_COLLECT_PICKAXE		= 0x00000010,
				 STATE_COLLECT_GROUND		= 0x00000020,
				 STATE_INTERECT				= 0x00000040,
				 STATE_CHEST_OPEN			= 0x00000080,
				 STATE_KNEELING_BEGIN		= 0x00000100,
				 STATE_KNEELING_IDLE		= 0x00000200,
				 STATE_REVIVE				= 0x00000400,
				 STATE_HURT					= 0x00000800,
				 STATE_KNOCKBACK			= 0x00001000,
				 STATE_ATTACK_0				= 0x00002000,
				 STATE_ATTACK_0_RETURN		= 0x00004000,
				 STATE_ATTACK_1				= 0x00008000,
				 STATE_ATTACK_1_RETURN		= 0x00010000,
				 STATE_ATTACK_2				= 0x00020000,
				 STATE_ATTACK_2_RETURN		= 0x00040000,
				 STATE_ATTACK_SPECIAL		= 0x00080000,
	};

	enum DIRECT { DIR_NONE = 0x00000000,
				  DIR_NORTH = 0x00000001,
				  DIR_WEST = 0x00000002,
				  DIR_SOUTH = 0x00000004,
				  DIR_EAST = 0x00000008 };

	enum HASWEAPON { HAS_NONE = 0x00000000, 
					 HAS_SWORD = 0x00000001 };

	enum HASTOOL { HAS_AXE = 0x00000001,
				   HAS_PICKAXE = 0x00000002 };

	enum WEAPONID { WEAPON_NONE, WEAPON_SUB, WEAPON_SPECIAL, WEAPON_SWORD, WEAPON_END };
	enum TOOLID { TOOL_AXE, TOOL_PICKAXE, TOOL_END };
	enum ARMORID { ARMOR_HELMET, ARMOR_CHESTPLATE, ARMOR_GLOVES, ARMOR_PANTS, ARMOR_SHOES, ARMOR_END };

private:
explicit CPlayer(ID3D11Device* pDevice, ID3D11DeviceContext* pContext) : CEntity(pDevice, pContext) { }
explicit CPlayer(const CPlayer& rhs) : CEntity(rhs) { }
virtual ~CPlayer() = default;

public:
const _float&						Get_ExpPercent() { return m_iExp / (_float)m_iMaxExp; }
const _int&							Get_MaxExp() { return m_iMaxExp; }
const _int&							Get_Level() { return m_iLevel; }
const _uint&						Get_Weapon() { return m_iWeapon; }
const _float&						Get_SpecialRatio();
_uint								Get_Special() { return (_uint)floor(m_fNumSpecial); }
const _bool&						Get_Tool(const TOOLID eID);

public:
void								Increase_Special(const _float& fPoint);
virtual const _bool&				Take_Damage(_int iDmg) override;
void								Add_Exp(const _uint& iExp);

public:
virtual HRESULT						Priority_Update_GameObject(const _float& fTimeDelta) override;
virtual HRESULT						Update_GameObject(const _float& fTimeDelta) override;
virtual HRESULT						Late_Update_GameObject(const _float& fTimeDelta) override;
virtual HRESULT						Render_GameObject() override;

public:
static CPlayer*						Create(ID3D11Device* pDevice, ID3D11DeviceContext* pContext);
virtual CGameObject*				Clone(void* pArg) override;
virtual void						Free() override;

private:
virtual HRESULT						Initialize_Prototype() override;
virtual HRESULT						Initialize_GameObject(void* pArg) override;

private:
HRESULT								Add_Components();
HRESULT								Add_Parts();
HRESULT								Bind_ShaderResources();
HRESULT								Key_Input(const _float& fTimeDelta);
HRESULT								Change_Tools(TOOLID eToolID);
HRESULT								Harvest_Resources();

private:
_bool								m_bLock = { false };

	_uint								m_iState = { STATE_IDLE };
	_uint								m_iDirect = { DIR_NONE };
	_uint								m_iWeapon = { HAS_NONE };
	_uint								m_iTools = { 0x00000000 };

	vector<class CPart*>				m_Tools;
	vector<class CPart*>				m_Weapons;

	_float								m_fRollingTime = { 0.f };

	Engine::CCollider*					m_pColliderCom = { nullptr };

	_uint								m_iAttackCombo = { 0 };
	_float								m_fMaxComboTime = { 1.5f };
	_float								m_fComboTime = { 0.f };

	_int								m_iMaxExp = { 1 };
	_int								m_iLevel = { 1 };

	_float								m_fMaxSpecial = { 0 };
	_float								m_fNumSpecial = { 0 };

	class CGameObject*					m_pHarvest = { nullptr };
	class CGameObject*					m_pTarget = { nullptr };
};

END
```

</details>

<details class="code-block">
<summary>Player.cpp — Key_Input <span class="file-badge">입력·이동·콤보 처리</span></summary>

```cpp
HRESULT CPlayer::Key_Input(const _float& fTimeDelta) {
    if (m_pGameInstance->Get_DIKeyDown(DIK_9)) {
        if (m_bDead && m_iState & STATE_KNEELING_IDLE) {
            m_iState = STATE_REVIVE;
            m_bDead = false;
        }
    }

    if (!m_bLock) {
        if (m_pGameInstance->Get_DIKeyState(DIK_L)) {
            if (m_pGameInstance->Get_DIKeyDown(DIK_8)) {
                m_iState = STATE_KNOCKBACK;
                m_bLock = true;
            }
            else if (m_pGameInstance->Get_DIKeyDown(DIK_9)) {
                if (!m_bDead && !(m_iState & STATE_KNEELING_IDLE)) {
                    m_iState = STATE_KNEELING_BEGIN;
                    m_bDead = true;
                    m_bLock = true;
                }
            }
            else if (m_pGameInstance->Get_DIKeyDown(DIK_0)) {
                if (!(m_iWeapon & HAS_SWORD)) {
                    Safe_Release(m_Parts[PART_TOOL]);
                    m_Parts[PART_TOOL] = m_Weapons[WEAPON_SWORD];
                    Safe_AddRef(m_Parts[PART_TOOL]);
                    m_iWeapon = HAS_SWORD;
                }
                else {
                    Safe_Release(m_Parts[PART_TOOL]);
                    m_Parts[PART_TOOL] = m_Weapons[WEAPON_NONE];
                    Safe_AddRef(m_Parts[PART_TOOL]);
                    m_iWeapon = HAS_NONE;
                }
            }
        }

        if (m_pGameInstance->Get_DIKeyDown(DIK_SPACE)) {
            if (!(m_iState & STATE_ROLLING)) {
                m_iState = STATE_ROLLING;
                m_fRollingTime = 0.f;
                m_bLock = true;
            }
        }

        if (m_pGameInstance->Get_DIKeyDown(DIK_W)) { if (!(m_iDirect & DIR_SOUTH)) { m_iDirect |= DIR_NORTH; } }
        if (m_pGameInstance->Get_DIKeyDown(DIK_S)) { if (!(m_iDirect & DIR_NORTH)) { m_iDirect |= DIR_SOUTH; } }
        if (m_pGameInstance->Get_DIKeyDown(DIK_A)) { if (!(m_iDirect & DIR_EAST)) { m_iDirect |= DIR_WEST; } }
        if (m_pGameInstance->Get_DIKeyDown(DIK_D)) { if (!(m_iDirect & DIR_WEST)) { m_iDirect |= DIR_EAST; } }

        if (m_pGameInstance->Get_DIMouseDown(DIM_LB)) {
            if (m_iState & STATE_IDLE || m_iState & STATE_WALK || m_iState & STATE_ATTACK_0_RETURN || m_iState & STATE_ATTACK_1_RETURN) {
                if (m_iAttackCombo == 0) { m_iState = STATE_ATTACK_0; ++m_iAttackCombo; }
                else if (m_iAttackCombo == 1) { m_iState = STATE_ATTACK_1; ++m_iAttackCombo; }
                else if (m_iAttackCombo == 2) { m_iState = STATE_ATTACK_2; m_iAttackCombo = 0; }
                m_fComboTime = 0.f;
                m_bLock = true;
                if (m_iWeapon & HAS_SWORD) { static_cast<CSword*>(m_Parts[PART_TOOL])->Disable(); }
                else if (m_iWeapon == HAS_NONE) {
                    if (m_iAttackCombo < 2) { static_cast<CHand*>(m_Parts[PART_TOOL])->Disable(); }
                    else { static_cast<CHand*>(m_Parts[PART_SUB])->Disable(); }
                }
            }
        }
        else if (m_pGameInstance->Get_DIMouseDown(DIM_RB) && m_fNumSpecial / 1.f > 0.f) {
            if (m_iState & STATE_IDLE || m_iState & STATE_WALK) {
                m_iState = STATE_ATTACK_SPECIAL;
                m_bLock = true;
                --m_fNumSpecial;
                if (m_iWeapon == HAS_NONE) { static_cast<CHand*>(m_Parts[PART_SPECIAL])->Disable(); }
            }
        }
    }

    if (m_pGameInstance->Get_DIKeyUp(DIK_W)) { if (m_iDirect & DIR_NORTH) { m_iDirect ^= DIR_NORTH; } }
    if (m_pGameInstance->Get_DIKeyUp(DIK_S)) { if (m_iDirect & DIR_SOUTH) { m_iDirect ^= DIR_SOUTH; } }
    if (m_pGameInstance->Get_DIKeyUp(DIK_A)) { if (m_iDirect & DIR_WEST) { m_iDirect ^= DIR_WEST; } }
    if (m_pGameInstance->Get_DIKeyUp(DIK_D)) { if (m_iDirect & DIR_EAST) { m_iDirect ^= DIR_EAST; } }

    if (m_iDirect == DIR_NORTH) { m_pTransformCom->Turn_RotationY(0.f, fTimeDelta); }
    if (m_iDirect == DIR_SOUTH) { m_pTransformCom->Turn_RotationY(XMConvertToRadians(180.f), fTimeDelta); }
    if (m_iDirect == DIR_WEST) { m_pTransformCom->Turn_RotationY(XMConvertToRadians(-90.f), fTimeDelta); }
    if (m_iDirect == DIR_EAST) { m_pTransformCom->Turn_RotationY(XMConvertToRadians(90.f), fTimeDelta); }
    if (m_iDirect & DIR_NORTH && m_iDirect & DIR_WEST) { m_pTransformCom->Turn_RotationY(XMConvertToRadians(-45.f), fTimeDelta); }
    if (m_iDirect & DIR_NORTH && m_iDirect & DIR_EAST) { m_pTransformCom->Turn_RotationY(XMConvertToRadians(45.f), fTimeDelta); }
    if (m_iDirect & DIR_SOUTH && m_iDirect & DIR_WEST) { m_pTransformCom->Turn_RotationY(XMConvertToRadians(225.f), fTimeDelta); }
    if (m_iDirect & DIR_SOUTH && m_iDirect & DIR_EAST) { m_pTransformCom->Turn_RotationY(XMConvertToRadians(135.f), fTimeDelta); }

    if (m_pGameInstance->Get_DIKeyState(DIK_W) || m_pGameInstance->Get_DIKeyState(DIK_A) || m_pGameInstance->Get_DIKeyState(DIK_S) || m_pGameInstance->Get_DIKeyState(DIK_D)) { if (!(m_iState & STATE_WALK) && (m_iState & STATE_IDLE)) { m_iState = STATE_WALK; } }

    if (m_iDirect == DIR_NONE) { if (m_iState & STATE_WALK) { m_iState = STATE_IDLE; } }

    return S_OK;
}
```

</details>

### 무기 (Sword / Hand)

무기는 플레이어 본체에 종속된 파트(`CPart`)로, 부모의 상태 포인터(`m_pParentState`)를 참조해 공격 모션 중에만 충돌체를 켭니다.
`Sword`의 `Priority_Update_GameObject`는 공격 상태에 들어가면 타이머를 초기화하고, 일정 시간이 지난 뒤 충돌을 활성화합니다.
`Update_GameObject`에서는 몬스터와 충돌(ENTER)하면 데미지를 주고, 특수 공격이 아니면 스페셜 게이지를 충전합니다.
`Late_Update_GameObject`에서는 부모의 소켓 행렬에 자신의 로컬 변환을 곱해, 무기가 손에 붙어 움직이도록 월드 행렬을 계산합니다.

<details class="code-block">
<summary>Sword.cpp <span class="file-badge">무기 충돌·소켓 부착</span></summary>

```cpp
HRESULT CSword::Priority_Update_GameObject(const _float& fTimeDelta) {
	if (!(*m_pParentState & CPlayer::STATE_ATTACK_0) && !(*m_pParentState & CPlayer::STATE_ATTACK_1) && !(*m_pParentState & CPlayer::STATE_ATTACK_2) && !(*m_pParentState & CPlayer::STATE_ATTACK_SPECIAL) && m_bEnable) { m_pColliderCom->Set_CollisionEnable(false); m_bEnable = false; }
	if (((*m_pParentState & CPlayer::STATE_ATTACK_0) || (*m_pParentState & CPlayer::STATE_ATTACK_1) || (*m_pParentState & CPlayer::STATE_ATTACK_2) || (*m_pParentState & CPlayer::STATE_ATTACK_SPECIAL)) && !m_bEnable) {
		m_bEnable = true;
		m_fTimeSum = 0.f;
	}

	m_fTimeSum += fTimeDelta;

	if (m_fTimeSum >= 0.5f) { m_pColliderCom->Set_CollisionEnable(true); }

	return S_OK;
}

HRESULT CSword::Update_GameObject(const _float& fTimeDelta) {
if (m_bEnable && m_pColliderCom->Get_CollisionEnable()) {
for (auto pGameObject : *COLLISION_MANAGER->Get_Collisions(L"Monster")) {
if (COLLISION_MANAGER->IsCollision(pGameObject, this) == CCollider::STATE_ENTER) {
static_cast<CEntity*>(pGameObject)->Take_Damage(static_cast<CEntity*>(m_pGameInstance->Get_Player())->Get_Damage());
if (!(*m_pParentState & CPlayer::STATE_ATTACK_SPECIAL)) { static_cast<CPlayer*>(m_pGameInstance->Get_Player())->Increase_Special(0.05f); }
}
}
}

	return S_OK;
}

HRESULT CSword::Late_Update_GameObject(const _float& fTimeDelta) {
_matrix		SocketMatrix = XMLoadFloat4x4(m_pSocketMatrix);

	for (size_t i = 0; i < 3; i++) { SocketMatrix.r[i] = XMVector3Normalize(SocketMatrix.r[i]); }

	XMStoreFloat4x4(&m_WorldMatrix, m_pTransformCom->Get_WorldMatrix() * SocketMatrix * XMLoadFloat4x4(m_pParentMatrix));

	FAILED_CHECK_RETURN(m_pColliderCom->Update_Collider(XMLoadFloat4x4(&m_WorldMatrix)), L"Failed to Update Collider", E_FAIL);

	if (*m_pParentWeapon & CPlayer::HAS_SWORD) { FAILED_CHECK_RETURN(m_pGameInstance->Add_RenderGameObject(m_eRenderGroup, this), L"Failed to Add RenderGroup", E_FAIL); }

#ifdef _DEBUG
FAILED_CHECK_RETURN(m_pGameInstance->Add_DebugComponent(m_pColliderCom), L"Failed to Excute : Add_DebugComponent", E_FAIL);
#endif

	return S_OK;
}
```

</details>

## 몬스터 AI

### Seekling — 추적·근접·원거리 복합

Seekling은 상황에 따라 플레이어와 거대 나무(Yggdrasil)를 번갈아 목표로 삼습니다.
`LookAtPos`에서 플레이어와의 거리를 계산해, 가까우면 플레이어를 쫓아가 근접 공격하고 멀면 Yggdrasil 쪽으로 방향을 틀어 원거리 투사체 공격 상태로 전환합니다.
`FireProjectile`은 원거리 공격 상태에서 일정 시간이 지나면 발사 소켓 위치에 투사체를 생성해 발사합니다.

<details class="code-block">
<summary>Seekling.cpp — LookAtPos / FireProjectile <span class="file-badge">추적·공격 상태 전환</span></summary>

```cpp
void CSeekling::LookAtPos(const _float& fTimeDelta) {
	if (m_iState & STATE_IDLE || m_iState & STATE_WALK || m_iState & STATE_HURT) { m_fDelayAcc += fTimeDelta; }

	_vector vSrc = m_pTransformCom->Get_Info(CTransform::INFO_POS);
	_vector vDst = m_pPlayer->Get_Transform()->Get_Info(CTransform::INFO_POS);

	_float fDist = XMVectorGetX(XMVector3Length(vDst - vSrc));

	_float fAngle = { 0.f };

	if (fDist <= 10.f) {
		fAngle = CCalculator::LookAtAngle(vSrc, vDst);

		if (!(m_iState & STATE_ATTACK_PLAYER) || !(m_iState & STATE_ATTACK_YGGDRASIL)) { m_pTransformCom->Turn_RotationY(fAngle, fTimeDelta); }

		if (fDist > 5.f && m_iState & STATE_IDLE) { m_iState = STATE_WALK; }
		else if (fDist <= 4.f && (m_iState & STATE_WALK || m_iState & STATE_IDLE) && m_fDelayAcc >= m_fDelay) { m_iState = STATE_ATTACK_PLAYER; static_cast<CSeekling_Weapon*>(m_Parts[PART_WEAPON])->Disable(); }
	}
	else {
		vDst = m_pYggdrasil->Get_Transform()->Get_Info(CTransform::INFO_POS);

		fDist = XMVectorGetX(XMVector3Length(vDst - vSrc));
		fAngle = CCalculator::LookAtAngle(vSrc, vDst);

		if ((fDist <= 11.5f) && (m_iState & STATE_WALK || m_iState & STATE_IDLE) && m_fDelayAcc >= m_fDelay) { m_iState = STATE_ATTACK_YGGDRASIL; m_bFire = false; m_fTimeAcc = 0.f; }
		else if ((fDist <= 11.5f) && m_fDelayAcc < m_fDelay) { m_iState = STATE_IDLE; }
		else if (m_iState & STATE_IDLE) { m_iState = STATE_WALK; }

		if (!(m_iState & STATE_ATTACK_PLAYER) || !(m_iState & STATE_ATTACK_YGGDRASIL)) { m_pTransformCom->Turn_RotationY(fAngle, fTimeDelta); }
	}

	m_pTransformCom->RotationSlerp(fTimeDelta);
}

void CSeekling::FireProjectile(const _float& fTimeDelta) {
if (m_iState != STATE_ATTACK_YGGDRASIL || m_bFire) { return; }

	m_fTimeAcc += fTimeDelta;

	if (m_fTimeAcc < 0.8f) { return; }

	m_bFire = true;

	CSeekling_Projectile::SEEKLING_PROJECTILE_DESC pDesc = { };
	pDesc.fRotationPerSec = 0.f;
	pDesc.fSpeedPerSec = 10.f;
	pDesc.fLifeTime = 2.f;
	XMStoreFloat4(&pDesc.vFireDir, m_pTransformCom->Get_Info(CTransform::INFO_LOOK));
	XMStoreFloat4(&pDesc.vStartPos, XMVectorSetW(XMVector3TransformCoord(XMLoadFloat4x4(static_cast<CSeekling_Body*>(m_Parts[PART_BODY])->Get_SocketMatrix("Minion_WarriorLDigit31")).r[3], m_pTransformCom->Get_WorldMatrix()), 1.f));
	pDesc.iDamage = m_iDamage;

	m_pGameInstance->Add_GameObject_To_Layer(LEVEL_GAMEPLAY, L"Layer_Projectile", L"Proto_GameObject_Seekling_Projectile", &pDesc);
}
```

</details>

### Bombling — 자폭 돌진

Bombling은 목표에 다가가 자폭하는 몬스터입니다.
`LookAtPos`에서 플레이어가 사거리 안에 있으면 다가가다가 충분히 가까워지면(`fDist < 2.5f`) 폭발 상태로 전환하고, 플레이어가 멀리 있으면 Yggdrasil을 향해 이동하다가 가까워지면 폭발합니다.
폭발이 확정되면 회전을 멈춰 그 자리에서 터지게 했습니다.

<details class="code-block">
<summary>Bombling.cpp — LookAtPos <span class="file-badge">자폭 돌진 로직</span></summary>

```cpp
void CBombling::LookAtPos(const _float& fTimeDelta) {
	if (m_bExplode || m_bDead) { return; }

	_vector vSrc = m_pTransformCom->Get_Info(CTransform::INFO_POS);
	_vector vDst = m_pPlayer->Get_Transform()->Get_Info(CTransform::INFO_POS);

	_float fDist = XMVectorGetX(XMVector3Length(vDst - vSrc));

	_float fAngle = { 0.f };

	if (fDist <= 10.f) {
		fAngle = CCalculator::LookAtAngle(vSrc, vDst);

		if (fDist > 5.f && m_iState & STATE_IDLE) { m_iState = STATE_WALK; }
		else if (fDist < 2.5f && !m_bExplode) { m_bExplode = true; m_iState = STATE_EXPLODE; }
	}
	else {
		vDst = m_pYggdrasil->Get_Transform()->Get_Info(CTransform::INFO_POS);

		fDist = XMVectorGetX(XMVector3Length(vDst - vSrc));
		fAngle = CCalculator::LookAtAngle(vSrc, vDst);

		if (fDist >= 9.f && m_iState & STATE_IDLE) { m_iState = STATE_WALK; }
		else if (fDist < 9.f && !m_bExplode) { m_bExplode = true; m_iState = STATE_EXPLODE; }
	}

	if (!m_bExplode) { m_pTransformCom->Turn_RotationY(fAngle, fTimeDelta); }

	m_pTransformCom->RotationSlerp(fTimeDelta);
}
```

</details>

### Spawner — 야간 몬스터 스폰

Spawner는 밤이 되면 일정 주기로 몬스터를 생성합니다.
`Priority_Update_GameObject`에서 누적 시간이 스폰 딜레이를 넘으면, 미리 정해 둔 스폰 지점 중 하나를 무작위로 골라 Seekling 또는 Bombling을 생성해 배치합니다.

<details class="code-block">
<summary>Spawner.cpp <span class="file-badge">스폰 주기·랜덤 배치</span></summary>

```cpp
HRESULT CSpawner::Priority_Update_GameObject(const _float& fTimeDelta) {
	if (m_bDead) { return E_FAIL; }

	m_fTimeAcc += fTimeDelta;

	if (m_fTimeAcc >= m_fSpawnDelay) {
		m_fTimeAcc = 0.f;
		_uint iRndPoint = rand() % (m_iNumSpawnPoints * 6) % m_iNumSpawnPoints;
		CGameObject* pGameObject = { nullptr };
		
		switch (rand() % 2) {
			case 0: {
				pGameObject = m_pGameInstance->Add_GameObject_To_Layer(LEVEL_GAMEPLAY, L"Layer_Night_Monster", L"Proto_GameObject_Bombling");
				NULL_CHECK_RETURN(pGameObject, L"Failed to Add GameObject(Bombling)", E_FAIL);
				break;
			}
			case 1: {
				pGameObject = m_pGameInstance->Add_GameObject_To_Layer(LEVEL_GAMEPLAY, L"Layer_Night_Monster", L"Proto_GameObject_Seekling");
				NULL_CHECK_RETURN(pGameObject, L"Failed to Add GameObject(Bombling)", E_FAIL);
				break;
			}
		}
		static_cast<CEntity*>(pGameObject)->Set_Pos(m_SpawnPoints[iRndPoint].x, m_SpawnPoints[iRndPoint].y, m_SpawnPoints[iRndPoint].z);
	}

	return S_OK;
}

HRESULT CSpawner::Initialize_GameObject(void* pArg) {
m_iNumSpawnPoints = 3;
m_SpawnPoints = new _float4[m_iNumSpawnPoints];
m_SpawnPoints[0] = _float4(-60.f, 0.f, 40.f, 1.f);
m_SpawnPoints[1] = _float4(60.f, 0.f, 40.f, 1.f);
m_SpawnPoints[2] = _float4(0.f, 0.f, -65.f, 1.f);
m_fSpawnDelay = 5.f;

	return S_OK;
}
```

</details>

## 렌더링 파이프라인

### 디퍼드 렌더링

렌더러는 오브젝트를 렌더 그룹별로 분류해 패스 순서대로 그리는 디퍼드 렌더링 구조입니다.
`Draw_Renderer`는 그림자 → 논블렌드(디퓨즈/노멀/뎁스 MRT) → 라이팅 → 최종 합성 → 블렌드 → UI 순으로 패스를 실행합니다.
반투명 오브젝트(`RENDER_BLEND`)는 그리기 전에 카메라와의 깊이를 기준으로 정렬해 알파 합성 순서가 올바르게 유지되도록 합니다.

<details class="code-block">
<summary>Renderer.cpp — Draw_Renderer <span class="file-badge">디퍼드 렌더 패스</span></summary>

```cpp
HRESULT CRenderer::Draw_Renderer() {
    FAILED_CHECK_RETURN(Render_Priority(), L"Failed to Excute : Render_Priority", E_FAIL);
    FAILED_CHECK_RETURN(Render_Shadow(), L"Failed to Excute : Render_Shadow", E_FAIL);
    FAILED_CHECK_RETURN(Render_Height(), L"Failed to Excute : Render_Height", E_FAIL);
    FAILED_CHECK_RETURN(Render_NonBlend(), L"Failed to Excute : Render_NonBlend", E_FAIL);
    FAILED_CHECK_RETURN(Render_Lights(), L"Failed to Excute : Render_Lights", E_FAIL);
    FAILED_CHECK_RETURN(Render_Final(), L"Failed to Excute : Render_Final", E_FAIL);
    FAILED_CHECK_RETURN(Render_NonLight(), L"Failed to Excute : Render_NonLight", E_FAIL);
    FAILED_CHECK_RETURN(Render_Blend(), L"Failed to Excute : Render_Blend", E_FAIL);
    FAILED_CHECK_RETURN(Render_UI(), L"Failed to Excute : Render_UI", E_FAIL);

#ifdef _DEBUG
//FAILED_CHECK_RETURN(Render_Debug(), L"Failed to Excute : Render_Debug", E_FAIL);
#endif

    return S_OK;
}

HRESULT CRenderer::Render_NonBlend() {
FAILED_CHECK_RETURN(m_pGameInstance->Begin_MultiRenderTarget(L"MRT_GameObjects"), L"Failed to Excute : Begin_MultiRenderTarget", E_FAIL);

    for (auto& pGameObject : m_RenderGameObjects[RENDER_NONBLEND]) { if (pGameObject) { pGameObject->Render_GameObject(); Safe_Release(pGameObject); } }
    m_RenderGameObjects[RENDER_NONBLEND].clear();

    FAILED_CHECK_RETURN(m_pGameInstance->End_MultiRenderTarget(), L"Failed to Excute : End_MultiRenderTarget", E_FAIL);

    return S_OK;
}

HRESULT CRenderer::Render_Blend() {
m_RenderGameObjects[RENDER_BLEND].sort([](CGameObject* pSrc, CGameObject* pDst)->_bool { return static_cast<CBlendObject*>(pSrc)->Get_Depth() > static_cast<CBlendObject*>(pDst)->Get_Depth(); });

    for (auto& pGameObject : m_RenderGameObjects[RENDER_BLEND]) { if (pGameObject) { pGameObject->Render_GameObject(); Safe_Release(pGameObject); } }
    m_RenderGameObjects[RENDER_BLEND].clear();

    return S_OK;
}
```

</details>

### 스키닝 애니메이션 셰이더

캐릭터 메시의 애니메이션은 GPU 스키닝으로 처리합니다.
정점 셰이더에서 각 정점의 본 인덱스(`vBlendIndex`)와 가중치(`vBlendWeight`)로 본 행렬을 가중 합산해 최종 본 행렬을 만든 뒤 정점을 변환합니다.
네 번째 가중치는 1에서 나머지 세 가중치의 합을 뺀 값으로 계산합니다.

<details class="code-block">
<summary>Shader_VtxAnimMesh.hlsl — VS_MAIN <span class="file-badge">GPU 스키닝 정점 셰이더</span></summary>

```hlsl
struct VS_IN {
    float3 vPosition : POSITION;
    float3 vNormal : NORMAL;
    float2 vTexCoord : TEXCOORD0;
    float3 vTangent : TANGENT;
    uint4 vBlendIndex : BLENDINDEX;
    float4 vBlendWeight : BLENDWEIGHT;
};

struct VS_OUT {
float4 vPosition : SV_POSITION;
float4 vNormal : NORMAL;
float2 vTexCoord : TEXCOORD0;
float4 vWorldPos : TEXCOORD1;
float4 vProjPos : TEXCOORD2;
};

VS_OUT VS_MAIN(VS_IN In) {
VS_OUT Out = (VS_OUT)0;

    float fWeightW = 1.f - (In.vBlendWeight.x + In.vBlendWeight.y + In.vBlendWeight.z);

    matrix BoneMatrix = g_BoneMatrices[In.vBlendIndex.x] * In.vBlendWeight.x + g_BoneMatrices[In.vBlendIndex.y] * In.vBlendWeight.y + g_BoneMatrices[In.vBlendIndex.z] * In.vBlendWeight.z + g_BoneMatrices[In.vBlendIndex.w] * fWeightW;

    vector vPosition = mul(float4(In.vPosition, 1.f), BoneMatrix);
    vector vNormal = mul(float4(In.vNormal, 0.f), BoneMatrix);

    matrix matWV, matWVP;

    matWV = mul(g_WorldMatrix, g_ViewMatrix);
    matWVP = mul(matWV, g_ProjMatrix);
    vPosition = mul(vPosition, matWVP);

    Out.vPosition = vPosition;
    Out.vNormal = mul(vNormal, g_WorldMatrix);
    Out.vTexCoord = In.vTexCoord;
    Out.vWorldPos = mul(float4(In.vPosition, 1.f), g_WorldMatrix);
    Out.vProjPos = Out.vPosition;

    return Out;
}
```

</details>

### 디졸브 이펙트

몬스터가 죽으면 노이즈 텍스처 기반 디졸브로 사라지는 효과를 픽셀 셰이더에서 처리합니다.
`smoothstep`으로 디졸브 경계를 계산하고, 경계 부근에 테두리 색을 더해 불타는 듯한 가장자리를 표현합니다.
임계값을 시간에 따라 올려 점점 사라지게 합니다.

<details class="code-block">
<summary>Shader_VtxAnimMesh.hlsl — PS_MAIN_DISSOLVE <span class="file-badge">디졸브 픽셀 셰이더</span></summary>

```hlsl
PS_OUT PS_MAIN_DISSOLVE(PS_IN In) {
    PS_OUT Out = (PS_OUT)0;

    vector vMtrlDiffuse = g_DiffuseTexture.Sample(LinearSampler, In.vTexCoord);
    float fNoise = g_NoiseTexture.Sample(LinearSampler, In.vTexCoord).r;
    
    if (vMtrlDiffuse.a <= 0.f) { discard; }
    
    float fDissolveFactor = smoothstep(g_fDissolveThreshold - g_fEdgeThickness, g_fDissolveThreshold, fNoise);
    
    vMtrlDiffuse.a *= fDissolveFactor;
    
    if (fDissolveFactor > 0.f && fDissolveFactor < 1.f) { vMtrlDiffuse.rgb += g_vEdgeColor.rgb * (1.f - fDissolveFactor); }
    else if (fDissolveFactor <= 0.f) { discard; }
    
    Out.vDiffuse = vMtrlDiffuse;
    Out.vNormal = vector(In.vNormal.xyz * 0.5f + 0.5f, 0.f);
    Out.vDepth = vector(In.vProjPos.z / In.vProjPos.w, In.vProjPos.w / g_vNearFarZ.y, 0.f, 0.f);
    
    return Out;
}
```

</details>
', '{"title":"Tribes of Midgard 모작 (DirectX11)","menu":"Tribes of Midgard 모작","subtitle":"DirectX11 프레임워크 기반 탑다운 로그라이크","thumbnail":"/media/thumbnails/tribes_of_midgard.webp","role":"전체 (엔진 프레임워크, 클라이언트 로직, 셰이더 등)","youtube_id":"TwHdZhRl3bs","period":"2024.09 ~ 2024.11 (약 3개월)","members":"1인 개발","github":"https://github.com/Pyke-Lee/Personal-Portfolio","tech":["C++","DirectX11","FMOD","HLSL"]}', '', 1, 10);
UPDATE pages SET html = '<h2 id="프로젝트-개요">프로젝트 개요</h2>
<p>탑다운 로그라이크 액션 게임 Tribes of Midgard를 모작한 개인 프로젝트입니다.
상용 엔진 없이 DirectX11을 직접 다루는 자체 프레임워크를 만들고, 그 위에 게임 로직을 구현하는 것을 목표로 했습니다.
프로젝트는 재사용 가능한 <strong>Engine 정적 라이브러리</strong>와 실제 게임을 구현한 <strong>Client</strong>로 나뉩니다.</p>
<h2 id="아키텍처">아키텍처</h2>
<p>엔진은 레벨(Level) → 레이어(Layer) → 게임오브젝트(GameObject) → 컴포넌트(Component)로 이어지는 계층 구조입니다.</p>
<ul>
<li><strong>GameInstance</strong> — 엔진의 모든 매니저에 접근하는 단일 진입점(퍼사드)</li>
<li><strong>GameObject_Manager</strong> — 프로토타입 등록·복제, 레이어별 오브젝트 관리 및 갱신</li>
<li><strong>Component_Manager</strong> — 레벨 단위로 컴포넌트 프로토타입을 보관·복제</li>
<li><strong>Renderer</strong> — 렌더 그룹별로 오브젝트를 모아 디퍼드 렌더링 파이프라인 실행</li>
<li><strong>Input_Device</strong> — DirectInput 기반 키보드·마우스 상태 관리</li>
</ul>
<p>모든 엔진 객체는 참조 카운팅 기반의 <code>CBase</code>를 상속받으며, <code>Safe_AddRef</code> / <code>Safe_Release</code>로 수명을 관리합니다.</p>
<h2 id="엔진-프레임워크">엔진 프레임워크</h2>
<h3 id="게임오브젝트-기반-구조">게임오브젝트 기반 구조</h3>
<p>모든 게임 오브젝트는 추상 클래스 <code>CGameObject</code>를 상속받습니다.
<code>CGameObject</code>는 Transform 컴포넌트를 기본으로 가지며, 그 밖의 컴포넌트(Shader, Model, Collider 등)는 <code>m_Components</code> 맵에서 이름으로 관리합니다.
<code>Clone</code>을 순수 가상 함수로 두고, 프로토타입 인스턴스를 복제해 실제 오브젝트를 생성합니다.</p>
<details class="code-block">
<summary>GameObject.h <span class="file-badge">게임오브젝트 기반 클래스</span></summary><pre><code class="language-cpp">#pragma once
#include &quot;Transform.h&quot;
#include &quot;Renderer.h&quot;

BEGIN(Engine)

class ENGINE_DLL CGameObject abstract : public CBase {
public:
struct GAMEOBJECT_DESC {
_float fCullingRange = { 1.f };
};

protected:
explicit CGameObject(ID3D11Device* pDevice, ID3D11DeviceContext* pContext);
explicit CGameObject(const CGameObject&amp; rhs);
virtual ~CGameObject() = default;

public:
class CTransform*							Get_Transform() { return m_pTransformCom; }

public:
virtual void								Set_Dead(const _bool&amp; bDead) { m_bDead = bDead; }

public:
virtual _bool								IsDead() { return m_bDead; }
virtual class CComponent*					Find_Component(const _wstring&amp; strComponentTag, _int iPartObjID = -1);

public:
virtual HRESULT								Priority_Update_GameObject(const _float&amp; fTimeDelta);
virtual HRESULT								Update_GameObject(const _float&amp; fTimeDelta);
virtual HRESULT								Late_Update_GameObject(const _float&amp; fTimeDelta);
virtual HRESULT								Render_GameObject();
virtual HRESULT								Render_GameObject_Height() { return S_OK; }
virtual HRESULT								Render_GameObject_Shadow() { return S_OK; }

public:
virtual CGameObject*						Clone(void* pArg) PURE;
virtual void								Free() override;

protected:
virtual HRESULT								Initialize_Prototype();
virtual HRESULT								Initialize_GameObject(void* pArg);

protected:
HRESULT										Add_Component(_uint iLevelIndex, const _wstring&amp; strProtoTag, const _wstring&amp; strComponentTag, class CComponent** ppOut, void* pArg = nullptr);

protected:
ID3D11Device*								m_pDevice = { nullptr };
ID3D11DeviceContext*						m_pContext = { nullptr };

	class CGameInstance*						m_pGameInstance = { nullptr };
	class CTransform*							m_pTransformCom = { nullptr };

	map&lt;const _wstring, class CComponent*&gt;		m_Components;

	CRenderer::RENDERGROUP						m_eRenderGroup = { CRenderer::RENDER_END };

	_bool										m_bDead = { false };

	_float										m_fCullingRange = { 1.f };
};

END
</code></pre>
</details><p><code>Add_Component</code>는 GameInstance를 통해 컴포넌트 프로토타입의 복제본을 받아 오고, 태그가 중복되지 않으면 <code>m_Components</code>에 등록한 뒤 참조 카운트를 올립니다.
<code>Free</code>에서는 보유한 컴포넌트를 모두 <code>Safe_Release</code>로 해제해 메모리 누수를 막습니다.</p>
<details class="code-block">
<summary>GameObject.cpp <span class="file-badge">컴포넌트 관리 구현</span></summary><pre><code class="language-cpp">#include &quot;GameObject.h&quot;
#include &quot;GameInstance.h&quot;

CGameObject::CGameObject(ID3D11Device* pDevice, ID3D11DeviceContext* pContext) {
m_pDevice = pDevice;
Safe_AddRef(m_pDevice);

	m_pContext = pContext;
	Safe_AddRef(m_pContext);

	m_pGameInstance = CGameInstance::Get_Instance();
	Safe_AddRef(m_pGameInstance);
}

CGameObject::CGameObject(const CGameObject&amp; rhs) {
m_pDevice = rhs.m_pDevice;
Safe_AddRef(m_pDevice);

	m_pContext = rhs.m_pContext;
	Safe_AddRef(m_pContext);

	m_pGameInstance = rhs.m_pGameInstance;
	Safe_AddRef(m_pGameInstance);

	m_fCullingRange = rhs.m_fCullingRange;
}

HRESULT CGameObject::Priority_Update_GameObject(const _float&amp; fTimeDelta) {
return S_OK;
}

HRESULT CGameObject::Update_GameObject(const _float&amp; fTimeDelta) {
return S_OK;
}

HRESULT CGameObject::Late_Update_GameObject(const _float&amp; fTimeDelta) {
return S_OK;
}

HRESULT CGameObject::Render_GameObject() {
return S_OK;
}

void CGameObject::Free() {
Safe_Release(m_pTransformCom);

	for (auto&amp; MyPair : m_Components) { Safe_Release(MyPair.second); }
	m_Components.clear();

	Safe_Release(m_pGameInstance);
	Safe_Release(m_pContext);
	Safe_Release(m_pDevice);
}

HRESULT CGameObject::Initialize_Prototype() {
return S_OK;
}

HRESULT CGameObject::Initialize_GameObject(void* pArg) {
m_pTransformCom = CTransform::Create(m_pDevice, m_pContext, pArg);
NULL_CHECK_RETURN(m_pTransformCom, L&quot;Variable is Null : CGameObject\nm_pTransformCom&quot;, E_FAIL);
m_Components.emplace(g_strTransformTag, m_pTransformCom);
Safe_AddRef(m_pTransformCom);

	if (pArg) {
		GAMEOBJECT_DESC* pDesc = static_cast&lt;GAMEOBJECT_DESC*&gt;(pArg);
		if (pDesc-&gt;fCullingRange &gt; 0.f) { m_fCullingRange = pDesc-&gt;fCullingRange; }
	}

	return S_OK;
}

HRESULT CGameObject::Add_Component(_uint iLevelIndex, const _wstring&amp; strProtoTag, const _wstring&amp; strComponentTag, CComponent** ppOut, void* pArg) {
CComponent* pComponent = m_pGameInstance-&gt;Clone_Prototype(iLevelIndex, strProtoTag, pArg);
NULL_CHECK_RETURN(pComponent, L&quot;Variable is Null : CGameObject::Add_Component\npComponent&quot;, E_FAIL);

	if (Find_Component(strComponentTag)) { return E_FAIL; }

	m_Components.emplace(strComponentTag, pComponent);
	*ppOut = pComponent;
	Safe_AddRef(pComponent);

	return S_OK;
}

CComponent* CGameObject::Find_Component(const _wstring&amp; strComponentTag, _int iPartObjID) {
auto iter = m_Components.find(strComponentTag);

	if (iter == m_Components.end()) { return nullptr; }

	return iter-&gt;second;
}
</code></pre>
</details><h3 id="프로토타입-패턴">프로토타입 패턴</h3>
<p>오브젝트 생성 비용을 줄이기 위해 프로토타입 패턴을 사용했습니다.
레벨을 로딩할 때 각 오브젝트의 원본(프로토타입)을 태그와 함께 등록해 두고, 실제로 배치할 때는 <code>Clone_Prototype</code>으로 복제본을 만들어 레이어에 추가합니다.
<code>Add_GameObject_To_Layer</code>는 프로토타입을 복제한 뒤, 대상 레이어가 없으면 새로 만들어 등록하고 있으면 기존 레이어에 추가합니다.</p>
<details class="code-block">
<summary>GameObject_Manager.cpp <span class="file-badge">프로토타입 등록·복제·레이어 관리</span></summary><pre><code class="language-cpp">#include &quot;GameObject_Manager.h&quot;
#include &quot;GameObject.h&quot;
#include &quot;Layer.h&quot;

HRESULT CGameObject_Manager::Add_Prototype(const _wstring&amp; strProtoTag, CGameObject* pProto) {
if (Find_Prototype(strProtoTag)) { return E_FAIL; }

	m_Prototypes.emplace(strProtoTag, pProto);

	return S_OK;
}

CGameObject* CGameObject_Manager::Clone_Prototype(const _wstring&amp; strProtoTag, void* pArg) {
CGameObject* pProto = Find_Prototype(strProtoTag);
NULL_CHECK_RETURN(pProto, L&quot;Variable is Null : CGameObject_Manager::Add_GameObject_To_Layer\npProto&quot;, nullptr);

	CGameObject* pGameObject = pProto-&gt;Clone(pArg);
	NULL_CHECK_RETURN(pProto, L&quot;Variable is Null : CGameObject_Manager::Add_GameObject_To_Layer\npGameObject&quot;, nullptr);

	return pGameObject;
}

CGameObject* CGameObject_Manager::Add_GameObject_To_Layer(_uint iLevelIndex, const _wstring&amp; strLayerTag, const _wstring&amp; strProtoTag, void* pArg) {
CGameObject* pProto = Find_Prototype(strProtoTag);
NULL_CHECK_RETURN(pProto, L&quot;Variable is Null : CGameObject_Manager::Add_GameObject_To_Layer\npProto&quot;, nullptr);

	CGameObject* pGameObject = pProto-&gt;Clone(pArg);
	NULL_CHECK_RETURN(pProto, L&quot;Variable is Null : CGameObject_Manager::Add_GameObject_To_Layer\npGameObject&quot;, nullptr);

	CLayer* pLayer = Find_Layer(iLevelIndex, strLayerTag);

	if (!pLayer) {
		pLayer = CLayer::Create();
		if (!pLayer) { MSG_BOX(L&quot;Variable is Null : CGameObject_Manager::Add_GameObject_To_Layer\npLayer&quot;); Safe_Release(pGameObject); return nullptr; }

		pLayer-&gt;Add_GameObject(pGameObject);
		m_pLayers[iLevelIndex].emplace(strLayerTag, pLayer);
	}
	else { pLayer-&gt;Add_GameObject(pGameObject); }

	return pGameObject;
}

HRESULT CGameObject_Manager::Clear_LayerByLevel(_uint iLevelIndex) {
if (iLevelIndex &gt;= m_iNumLevels || iLevelIndex &lt; 0) { return E_FAIL; }

	for (auto&amp; MyPair : m_pLayers[iLevelIndex]) { Safe_Release(MyPair.second); }
	m_pLayers[iLevelIndex].clear();

	return S_OK;
}

void CGameObject_Manager::Priority_Update_GameObject(const _float&amp; fTimeDelta) {
for (size_t i = 0; i &lt; m_iNumLevels; ++i) { for (auto&amp; MyPair : m_pLayers[i]) { if (MyPair.second) { MyPair.second-&gt;Priority_Update_GameObject(fTimeDelta); } } }
}

void CGameObject_Manager::Update_GameObject(const _float&amp; fTimeDelta) {
for (size_t i = 0; i &lt; m_iNumLevels; ++i) { for (auto&amp; MyPair : m_pLayers[i]) { if (MyPair.second) { MyPair.second-&gt;Update_GameObject(fTimeDelta); } } }
}

void CGameObject_Manager::Late_Update_GameObject(const _float&amp; fTimeDelta) {
for (size_t i = 0; i &lt; m_iNumLevels; ++i) { for (auto&amp; MyPair : m_pLayers[i]) { if (MyPair.second) { MyPair.second-&gt;Late_Update_GameObject(fTimeDelta); } } }
}

CGameObject_Manager* CGameObject_Manager::Create(_uint iNumLevels) {
CGameObject_Manager* pInstance = new CGameObject_Manager();

	FAILED_CHECK_RELEASE(pInstance-&gt;Initialize_GameObject_Manager(iNumLevels), pInstance, L&quot;Failed to Create : CGameObject_Manager&quot;);

	return pInstance;
}

void CGameObject_Manager::Free() {
for (size_t i = 0; i &lt; m_iNumLevels; ++i) { for (auto&amp; MyPair : m_pLayers[i]) { Safe_Release(MyPair.second); } m_pLayers[i].clear(); }
Safe_Delete_Array(m_pLayers);

	for (auto&amp; MyPair : m_Prototypes) { Safe_Release(MyPair.second); }
	m_Prototypes.clear();
}

HRESULT CGameObject_Manager::Initialize_GameObject_Manager(_uint iNumLevels) {
if (m_pLayers) { return E_FAIL; }

	m_iNumLevels = iNumLevels;
	m_pLayers = new LAYERS[m_iNumLevels];

	return S_OK;
}

CGameObject* CGameObject_Manager::Find_Prototype(const _wstring&amp; strProtoTag) {
auto iter = m_Prototypes.find(strProtoTag);

	if (iter == m_Prototypes.end()) { return nullptr; }

	return iter-&gt;second;
}

CComponent* CGameObject_Manager::Get_Component(_uint iLevelIndex, const _wstring&amp; strLayerTag, const _wstring&amp; strComponentTag, _uint iIndex, _int iPartObjID) {
CLayer* pLayer = Find_Layer(iLevelIndex, strLayerTag);
NULL_CHECK_RETURN(pLayer, L&quot;Variable is Null : pLayer&quot;, nullptr);

	return pLayer-&gt;Get_Component(strComponentTag, iIndex, iPartObjID);
}

CGameObject* CGameObject_Manager::Find_GameObject(_uint iLevelIndex, const _wstring&amp; strLayerTag, _uint iIndex) {
if (iLevelIndex &gt;= m_iNumLevels || iLevelIndex &lt; 0) { return nullptr; }

	auto iter = m_pLayers[iLevelIndex].find(strLayerTag);

	if (iter == m_pLayers[iLevelIndex].end()) { return nullptr; }

	return iter-&gt;second-&gt;Find_GameObject(iIndex);
}

CLayer* CGameObject_Manager::Find_Layer(_uint iLevelIndex, const _wstring&amp; strLayerTag) {
if (iLevelIndex &gt;= m_iNumLevels || iLevelIndex &lt; 0) { return nullptr; }

	auto iter = m_pLayers[iLevelIndex].find(strLayerTag);

	if (iter == m_pLayers[iLevelIndex].end()) { return nullptr; }

	return iter-&gt;second;
}
</code></pre>
</details><h2 id="플레이어-시스템">플레이어 시스템</h2>
<h3 id="상태방향-비트플래그와-입력-처리">상태·방향 비트플래그와 입력 처리</h3>
<p>플레이어의 상태(<code>STATE</code>)와 방향(<code>DIRECT</code>)을 비트플래그로 정의해, 여러 상태를 동시에 표현하고 방향키 조합으로 8방향 회전을 처리합니다.
<code>Key_Input</code>은 DirectInput 입력 상태를 읽어 이동·구르기·무기 교체·공격 콤보를 처리합니다.
좌클릭을 연타하면 3단 콤보(<code>STATE_ATTACK_0</code> → <code>1</code> → <code>2</code>)가 이어지고, 우클릭은 스페셜 게이지를 소모하는 특수 공격입니다.
방향키 조합에 따라 <code>Turn_RotationY</code>로 캐릭터를 해당 각도로 회전시킵니다.</p>
<details class="code-block">
<summary>Player.h <span class="file-badge">플레이어 클래스 구조</span></summary><pre><code class="language-cpp">#pragma once
#include &quot;Client_Define.h&quot;
#include &quot;Entity.h&quot;

BEGIN(Engine)
class CCollider;
END

BEGIN(Client)

class CPlayer final : public CEntity {
public:
enum PARTID { PART_BODY, PART_TOOL, PART_SUB, PART_SPECIAL, PART_HELMET, PART_CHEST, PART_GLOVES, PART_PANTS, PART_SHOES, PART_EFFECT, PART_END };

	enum STATE { STATE_IDLE					= 0x00000001,
				 STATE_WALK					= 0x00000002,
				 STATE_ROLLING				= 0x00000004,
				 STATE_COLLECT_AXE			= 0x00000008,
				 STATE_COLLECT_PICKAXE		= 0x00000010,
				 STATE_COLLECT_GROUND		= 0x00000020,
				 STATE_INTERECT				= 0x00000040,
				 STATE_CHEST_OPEN			= 0x00000080,
				 STATE_KNEELING_BEGIN		= 0x00000100,
				 STATE_KNEELING_IDLE		= 0x00000200,
				 STATE_REVIVE				= 0x00000400,
				 STATE_HURT					= 0x00000800,
				 STATE_KNOCKBACK			= 0x00001000,
				 STATE_ATTACK_0				= 0x00002000,
				 STATE_ATTACK_0_RETURN		= 0x00004000,
				 STATE_ATTACK_1				= 0x00008000,
				 STATE_ATTACK_1_RETURN		= 0x00010000,
				 STATE_ATTACK_2				= 0x00020000,
				 STATE_ATTACK_2_RETURN		= 0x00040000,
				 STATE_ATTACK_SPECIAL		= 0x00080000,
	};

	enum DIRECT { DIR_NONE = 0x00000000,
				  DIR_NORTH = 0x00000001,
				  DIR_WEST = 0x00000002,
				  DIR_SOUTH = 0x00000004,
				  DIR_EAST = 0x00000008 };

	enum HASWEAPON { HAS_NONE = 0x00000000, 
					 HAS_SWORD = 0x00000001 };

	enum HASTOOL { HAS_AXE = 0x00000001,
				   HAS_PICKAXE = 0x00000002 };

	enum WEAPONID { WEAPON_NONE, WEAPON_SUB, WEAPON_SPECIAL, WEAPON_SWORD, WEAPON_END };
	enum TOOLID { TOOL_AXE, TOOL_PICKAXE, TOOL_END };
	enum ARMORID { ARMOR_HELMET, ARMOR_CHESTPLATE, ARMOR_GLOVES, ARMOR_PANTS, ARMOR_SHOES, ARMOR_END };

private:
explicit CPlayer(ID3D11Device* pDevice, ID3D11DeviceContext* pContext) : CEntity(pDevice, pContext) { }
explicit CPlayer(const CPlayer&amp; rhs) : CEntity(rhs) { }
virtual ~CPlayer() = default;

public:
const _float&amp;						Get_ExpPercent() { return m_iExp / (_float)m_iMaxExp; }
const _int&amp;							Get_MaxExp() { return m_iMaxExp; }
const _int&amp;							Get_Level() { return m_iLevel; }
const _uint&amp;						Get_Weapon() { return m_iWeapon; }
const _float&amp;						Get_SpecialRatio();
_uint								Get_Special() { return (_uint)floor(m_fNumSpecial); }
const _bool&amp;						Get_Tool(const TOOLID eID);

public:
void								Increase_Special(const _float&amp; fPoint);
virtual const _bool&amp;				Take_Damage(_int iDmg) override;
void								Add_Exp(const _uint&amp; iExp);

public:
virtual HRESULT						Priority_Update_GameObject(const _float&amp; fTimeDelta) override;
virtual HRESULT						Update_GameObject(const _float&amp; fTimeDelta) override;
virtual HRESULT						Late_Update_GameObject(const _float&amp; fTimeDelta) override;
virtual HRESULT						Render_GameObject() override;

public:
static CPlayer*						Create(ID3D11Device* pDevice, ID3D11DeviceContext* pContext);
virtual CGameObject*				Clone(void* pArg) override;
virtual void						Free() override;

private:
virtual HRESULT						Initialize_Prototype() override;
virtual HRESULT						Initialize_GameObject(void* pArg) override;

private:
HRESULT								Add_Components();
HRESULT								Add_Parts();
HRESULT								Bind_ShaderResources();
HRESULT								Key_Input(const _float&amp; fTimeDelta);
HRESULT								Change_Tools(TOOLID eToolID);
HRESULT								Harvest_Resources();

private:
_bool								m_bLock = { false };

	_uint								m_iState = { STATE_IDLE };
	_uint								m_iDirect = { DIR_NONE };
	_uint								m_iWeapon = { HAS_NONE };
	_uint								m_iTools = { 0x00000000 };

	vector&lt;class CPart*&gt;				m_Tools;
	vector&lt;class CPart*&gt;				m_Weapons;

	_float								m_fRollingTime = { 0.f };

	Engine::CCollider*					m_pColliderCom = { nullptr };

	_uint								m_iAttackCombo = { 0 };
	_float								m_fMaxComboTime = { 1.5f };
	_float								m_fComboTime = { 0.f };

	_int								m_iMaxExp = { 1 };
	_int								m_iLevel = { 1 };

	_float								m_fMaxSpecial = { 0 };
	_float								m_fNumSpecial = { 0 };

	class CGameObject*					m_pHarvest = { nullptr };
	class CGameObject*					m_pTarget = { nullptr };
};

END
</code></pre>
</details><details class="code-block">
<summary>Player.cpp — Key_Input <span class="file-badge">입력·이동·콤보 처리</span></summary><pre><code class="language-cpp">HRESULT CPlayer::Key_Input(const _float&amp; fTimeDelta) {
    if (m_pGameInstance-&gt;Get_DIKeyDown(DIK_9)) {
        if (m_bDead &amp;&amp; m_iState &amp; STATE_KNEELING_IDLE) {
            m_iState = STATE_REVIVE;
            m_bDead = false;
        }
    }

    if (!m_bLock) {
        if (m_pGameInstance-&gt;Get_DIKeyState(DIK_L)) {
            if (m_pGameInstance-&gt;Get_DIKeyDown(DIK_8)) {
                m_iState = STATE_KNOCKBACK;
                m_bLock = true;
            }
            else if (m_pGameInstance-&gt;Get_DIKeyDown(DIK_9)) {
                if (!m_bDead &amp;&amp; !(m_iState &amp; STATE_KNEELING_IDLE)) {
                    m_iState = STATE_KNEELING_BEGIN;
                    m_bDead = true;
                    m_bLock = true;
                }
            }
            else if (m_pGameInstance-&gt;Get_DIKeyDown(DIK_0)) {
                if (!(m_iWeapon &amp; HAS_SWORD)) {
                    Safe_Release(m_Parts[PART_TOOL]);
                    m_Parts[PART_TOOL] = m_Weapons[WEAPON_SWORD];
                    Safe_AddRef(m_Parts[PART_TOOL]);
                    m_iWeapon = HAS_SWORD;
                }
                else {
                    Safe_Release(m_Parts[PART_TOOL]);
                    m_Parts[PART_TOOL] = m_Weapons[WEAPON_NONE];
                    Safe_AddRef(m_Parts[PART_TOOL]);
                    m_iWeapon = HAS_NONE;
                }
            }
        }

        if (m_pGameInstance-&gt;Get_DIKeyDown(DIK_SPACE)) {
            if (!(m_iState &amp; STATE_ROLLING)) {
                m_iState = STATE_ROLLING;
                m_fRollingTime = 0.f;
                m_bLock = true;
            }
        }

        if (m_pGameInstance-&gt;Get_DIKeyDown(DIK_W)) { if (!(m_iDirect &amp; DIR_SOUTH)) { m_iDirect |= DIR_NORTH; } }
        if (m_pGameInstance-&gt;Get_DIKeyDown(DIK_S)) { if (!(m_iDirect &amp; DIR_NORTH)) { m_iDirect |= DIR_SOUTH; } }
        if (m_pGameInstance-&gt;Get_DIKeyDown(DIK_A)) { if (!(m_iDirect &amp; DIR_EAST)) { m_iDirect |= DIR_WEST; } }
        if (m_pGameInstance-&gt;Get_DIKeyDown(DIK_D)) { if (!(m_iDirect &amp; DIR_WEST)) { m_iDirect |= DIR_EAST; } }

        if (m_pGameInstance-&gt;Get_DIMouseDown(DIM_LB)) {
            if (m_iState &amp; STATE_IDLE || m_iState &amp; STATE_WALK || m_iState &amp; STATE_ATTACK_0_RETURN || m_iState &amp; STATE_ATTACK_1_RETURN) {
                if (m_iAttackCombo == 0) { m_iState = STATE_ATTACK_0; ++m_iAttackCombo; }
                else if (m_iAttackCombo == 1) { m_iState = STATE_ATTACK_1; ++m_iAttackCombo; }
                else if (m_iAttackCombo == 2) { m_iState = STATE_ATTACK_2; m_iAttackCombo = 0; }
                m_fComboTime = 0.f;
                m_bLock = true;
                if (m_iWeapon &amp; HAS_SWORD) { static_cast&lt;CSword*&gt;(m_Parts[PART_TOOL])-&gt;Disable(); }
                else if (m_iWeapon == HAS_NONE) {
                    if (m_iAttackCombo &lt; 2) { static_cast&lt;CHand*&gt;(m_Parts[PART_TOOL])-&gt;Disable(); }
                    else { static_cast&lt;CHand*&gt;(m_Parts[PART_SUB])-&gt;Disable(); }
                }
            }
        }
        else if (m_pGameInstance-&gt;Get_DIMouseDown(DIM_RB) &amp;&amp; m_fNumSpecial / 1.f &gt; 0.f) {
            if (m_iState &amp; STATE_IDLE || m_iState &amp; STATE_WALK) {
                m_iState = STATE_ATTACK_SPECIAL;
                m_bLock = true;
                --m_fNumSpecial;
                if (m_iWeapon == HAS_NONE) { static_cast&lt;CHand*&gt;(m_Parts[PART_SPECIAL])-&gt;Disable(); }
            }
        }
    }

    if (m_pGameInstance-&gt;Get_DIKeyUp(DIK_W)) { if (m_iDirect &amp; DIR_NORTH) { m_iDirect ^= DIR_NORTH; } }
    if (m_pGameInstance-&gt;Get_DIKeyUp(DIK_S)) { if (m_iDirect &amp; DIR_SOUTH) { m_iDirect ^= DIR_SOUTH; } }
    if (m_pGameInstance-&gt;Get_DIKeyUp(DIK_A)) { if (m_iDirect &amp; DIR_WEST) { m_iDirect ^= DIR_WEST; } }
    if (m_pGameInstance-&gt;Get_DIKeyUp(DIK_D)) { if (m_iDirect &amp; DIR_EAST) { m_iDirect ^= DIR_EAST; } }

    if (m_iDirect == DIR_NORTH) { m_pTransformCom-&gt;Turn_RotationY(0.f, fTimeDelta); }
    if (m_iDirect == DIR_SOUTH) { m_pTransformCom-&gt;Turn_RotationY(XMConvertToRadians(180.f), fTimeDelta); }
    if (m_iDirect == DIR_WEST) { m_pTransformCom-&gt;Turn_RotationY(XMConvertToRadians(-90.f), fTimeDelta); }
    if (m_iDirect == DIR_EAST) { m_pTransformCom-&gt;Turn_RotationY(XMConvertToRadians(90.f), fTimeDelta); }
    if (m_iDirect &amp; DIR_NORTH &amp;&amp; m_iDirect &amp; DIR_WEST) { m_pTransformCom-&gt;Turn_RotationY(XMConvertToRadians(-45.f), fTimeDelta); }
    if (m_iDirect &amp; DIR_NORTH &amp;&amp; m_iDirect &amp; DIR_EAST) { m_pTransformCom-&gt;Turn_RotationY(XMConvertToRadians(45.f), fTimeDelta); }
    if (m_iDirect &amp; DIR_SOUTH &amp;&amp; m_iDirect &amp; DIR_WEST) { m_pTransformCom-&gt;Turn_RotationY(XMConvertToRadians(225.f), fTimeDelta); }
    if (m_iDirect &amp; DIR_SOUTH &amp;&amp; m_iDirect &amp; DIR_EAST) { m_pTransformCom-&gt;Turn_RotationY(XMConvertToRadians(135.f), fTimeDelta); }

    if (m_pGameInstance-&gt;Get_DIKeyState(DIK_W) || m_pGameInstance-&gt;Get_DIKeyState(DIK_A) || m_pGameInstance-&gt;Get_DIKeyState(DIK_S) || m_pGameInstance-&gt;Get_DIKeyState(DIK_D)) { if (!(m_iState &amp; STATE_WALK) &amp;&amp; (m_iState &amp; STATE_IDLE)) { m_iState = STATE_WALK; } }

    if (m_iDirect == DIR_NONE) { if (m_iState &amp; STATE_WALK) { m_iState = STATE_IDLE; } }

    return S_OK;
}
</code></pre>
</details><h3 id="무기-sword--hand">무기 (Sword / Hand)</h3>
<p>무기는 플레이어 본체에 종속된 파트(<code>CPart</code>)로, 부모의 상태 포인터(<code>m_pParentState</code>)를 참조해 공격 모션 중에만 충돌체를 켭니다.
<code>Sword</code>의 <code>Priority_Update_GameObject</code>는 공격 상태에 들어가면 타이머를 초기화하고, 일정 시간이 지난 뒤 충돌을 활성화합니다.
<code>Update_GameObject</code>에서는 몬스터와 충돌(ENTER)하면 데미지를 주고, 특수 공격이 아니면 스페셜 게이지를 충전합니다.
<code>Late_Update_GameObject</code>에서는 부모의 소켓 행렬에 자신의 로컬 변환을 곱해, 무기가 손에 붙어 움직이도록 월드 행렬을 계산합니다.</p>
<details class="code-block">
<summary>Sword.cpp <span class="file-badge">무기 충돌·소켓 부착</span></summary><pre><code class="language-cpp">HRESULT CSword::Priority_Update_GameObject(const _float&amp; fTimeDelta) {
	if (!(*m_pParentState &amp; CPlayer::STATE_ATTACK_0) &amp;&amp; !(*m_pParentState &amp; CPlayer::STATE_ATTACK_1) &amp;&amp; !(*m_pParentState &amp; CPlayer::STATE_ATTACK_2) &amp;&amp; !(*m_pParentState &amp; CPlayer::STATE_ATTACK_SPECIAL) &amp;&amp; m_bEnable) { m_pColliderCom-&gt;Set_CollisionEnable(false); m_bEnable = false; }
	if (((*m_pParentState &amp; CPlayer::STATE_ATTACK_0) || (*m_pParentState &amp; CPlayer::STATE_ATTACK_1) || (*m_pParentState &amp; CPlayer::STATE_ATTACK_2) || (*m_pParentState &amp; CPlayer::STATE_ATTACK_SPECIAL)) &amp;&amp; !m_bEnable) {
		m_bEnable = true;
		m_fTimeSum = 0.f;
	}

	m_fTimeSum += fTimeDelta;

	if (m_fTimeSum &gt;= 0.5f) { m_pColliderCom-&gt;Set_CollisionEnable(true); }

	return S_OK;
}

HRESULT CSword::Update_GameObject(const _float&amp; fTimeDelta) {
if (m_bEnable &amp;&amp; m_pColliderCom-&gt;Get_CollisionEnable()) {
for (auto pGameObject : *COLLISION_MANAGER-&gt;Get_Collisions(L&quot;Monster&quot;)) {
if (COLLISION_MANAGER-&gt;IsCollision(pGameObject, this) == CCollider::STATE_ENTER) {
static_cast&lt;CEntity*&gt;(pGameObject)-&gt;Take_Damage(static_cast&lt;CEntity*&gt;(m_pGameInstance-&gt;Get_Player())-&gt;Get_Damage());
if (!(*m_pParentState &amp; CPlayer::STATE_ATTACK_SPECIAL)) { static_cast&lt;CPlayer*&gt;(m_pGameInstance-&gt;Get_Player())-&gt;Increase_Special(0.05f); }
}
}
}

	return S_OK;
}

HRESULT CSword::Late_Update_GameObject(const _float&amp; fTimeDelta) {
_matrix		SocketMatrix = XMLoadFloat4x4(m_pSocketMatrix);

	for (size_t i = 0; i &lt; 3; i++) { SocketMatrix.r[i] = XMVector3Normalize(SocketMatrix.r[i]); }

	XMStoreFloat4x4(&amp;m_WorldMatrix, m_pTransformCom-&gt;Get_WorldMatrix() * SocketMatrix * XMLoadFloat4x4(m_pParentMatrix));

	FAILED_CHECK_RETURN(m_pColliderCom-&gt;Update_Collider(XMLoadFloat4x4(&amp;m_WorldMatrix)), L&quot;Failed to Update Collider&quot;, E_FAIL);

	if (*m_pParentWeapon &amp; CPlayer::HAS_SWORD) { FAILED_CHECK_RETURN(m_pGameInstance-&gt;Add_RenderGameObject(m_eRenderGroup, this), L&quot;Failed to Add RenderGroup&quot;, E_FAIL); }

#ifdef _DEBUG
FAILED_CHECK_RETURN(m_pGameInstance-&gt;Add_DebugComponent(m_pColliderCom), L&quot;Failed to Excute : Add_DebugComponent&quot;, E_FAIL);
#endif

	return S_OK;
}
</code></pre>
</details><h2 id="몬스터-ai">몬스터 AI</h2>
<h3 id="seekling--추적근접원거리-복합">Seekling — 추적·근접·원거리 복합</h3>
<p>Seekling은 상황에 따라 플레이어와 거대 나무(Yggdrasil)를 번갈아 목표로 삼습니다.
<code>LookAtPos</code>에서 플레이어와의 거리를 계산해, 가까우면 플레이어를 쫓아가 근접 공격하고 멀면 Yggdrasil 쪽으로 방향을 틀어 원거리 투사체 공격 상태로 전환합니다.
<code>FireProjectile</code>은 원거리 공격 상태에서 일정 시간이 지나면 발사 소켓 위치에 투사체를 생성해 발사합니다.</p>
<details class="code-block">
<summary>Seekling.cpp — LookAtPos / FireProjectile <span class="file-badge">추적·공격 상태 전환</span></summary><pre><code class="language-cpp">void CSeekling::LookAtPos(const _float&amp; fTimeDelta) {
	if (m_iState &amp; STATE_IDLE || m_iState &amp; STATE_WALK || m_iState &amp; STATE_HURT) { m_fDelayAcc += fTimeDelta; }

	_vector vSrc = m_pTransformCom-&gt;Get_Info(CTransform::INFO_POS);
	_vector vDst = m_pPlayer-&gt;Get_Transform()-&gt;Get_Info(CTransform::INFO_POS);

	_float fDist = XMVectorGetX(XMVector3Length(vDst - vSrc));

	_float fAngle = { 0.f };

	if (fDist &lt;= 10.f) {
		fAngle = CCalculator::LookAtAngle(vSrc, vDst);

		if (!(m_iState &amp; STATE_ATTACK_PLAYER) || !(m_iState &amp; STATE_ATTACK_YGGDRASIL)) { m_pTransformCom-&gt;Turn_RotationY(fAngle, fTimeDelta); }

		if (fDist &gt; 5.f &amp;&amp; m_iState &amp; STATE_IDLE) { m_iState = STATE_WALK; }
		else if (fDist &lt;= 4.f &amp;&amp; (m_iState &amp; STATE_WALK || m_iState &amp; STATE_IDLE) &amp;&amp; m_fDelayAcc &gt;= m_fDelay) { m_iState = STATE_ATTACK_PLAYER; static_cast&lt;CSeekling_Weapon*&gt;(m_Parts[PART_WEAPON])-&gt;Disable(); }
	}
	else {
		vDst = m_pYggdrasil-&gt;Get_Transform()-&gt;Get_Info(CTransform::INFO_POS);

		fDist = XMVectorGetX(XMVector3Length(vDst - vSrc));
		fAngle = CCalculator::LookAtAngle(vSrc, vDst);

		if ((fDist &lt;= 11.5f) &amp;&amp; (m_iState &amp; STATE_WALK || m_iState &amp; STATE_IDLE) &amp;&amp; m_fDelayAcc &gt;= m_fDelay) { m_iState = STATE_ATTACK_YGGDRASIL; m_bFire = false; m_fTimeAcc = 0.f; }
		else if ((fDist &lt;= 11.5f) &amp;&amp; m_fDelayAcc &lt; m_fDelay) { m_iState = STATE_IDLE; }
		else if (m_iState &amp; STATE_IDLE) { m_iState = STATE_WALK; }

		if (!(m_iState &amp; STATE_ATTACK_PLAYER) || !(m_iState &amp; STATE_ATTACK_YGGDRASIL)) { m_pTransformCom-&gt;Turn_RotationY(fAngle, fTimeDelta); }
	}

	m_pTransformCom-&gt;RotationSlerp(fTimeDelta);
}

void CSeekling::FireProjectile(const _float&amp; fTimeDelta) {
if (m_iState != STATE_ATTACK_YGGDRASIL || m_bFire) { return; }

	m_fTimeAcc += fTimeDelta;

	if (m_fTimeAcc &lt; 0.8f) { return; }

	m_bFire = true;

	CSeekling_Projectile::SEEKLING_PROJECTILE_DESC pDesc = { };
	pDesc.fRotationPerSec = 0.f;
	pDesc.fSpeedPerSec = 10.f;
	pDesc.fLifeTime = 2.f;
	XMStoreFloat4(&amp;pDesc.vFireDir, m_pTransformCom-&gt;Get_Info(CTransform::INFO_LOOK));
	XMStoreFloat4(&amp;pDesc.vStartPos, XMVectorSetW(XMVector3TransformCoord(XMLoadFloat4x4(static_cast&lt;CSeekling_Body*&gt;(m_Parts[PART_BODY])-&gt;Get_SocketMatrix(&quot;Minion_WarriorLDigit31&quot;)).r[3], m_pTransformCom-&gt;Get_WorldMatrix()), 1.f));
	pDesc.iDamage = m_iDamage;

	m_pGameInstance-&gt;Add_GameObject_To_Layer(LEVEL_GAMEPLAY, L&quot;Layer_Projectile&quot;, L&quot;Proto_GameObject_Seekling_Projectile&quot;, &amp;pDesc);
}
</code></pre>
</details><h3 id="bombling--자폭-돌진">Bombling — 자폭 돌진</h3>
<p>Bombling은 목표에 다가가 자폭하는 몬스터입니다.
<code>LookAtPos</code>에서 플레이어가 사거리 안에 있으면 다가가다가 충분히 가까워지면(<code>fDist &lt; 2.5f</code>) 폭발 상태로 전환하고, 플레이어가 멀리 있으면 Yggdrasil을 향해 이동하다가 가까워지면 폭발합니다.
폭발이 확정되면 회전을 멈춰 그 자리에서 터지게 했습니다.</p>
<details class="code-block">
<summary>Bombling.cpp — LookAtPos <span class="file-badge">자폭 돌진 로직</span></summary><pre><code class="language-cpp">void CBombling::LookAtPos(const _float&amp; fTimeDelta) {
	if (m_bExplode || m_bDead) { return; }

	_vector vSrc = m_pTransformCom-&gt;Get_Info(CTransform::INFO_POS);
	_vector vDst = m_pPlayer-&gt;Get_Transform()-&gt;Get_Info(CTransform::INFO_POS);

	_float fDist = XMVectorGetX(XMVector3Length(vDst - vSrc));

	_float fAngle = { 0.f };

	if (fDist &lt;= 10.f) {
		fAngle = CCalculator::LookAtAngle(vSrc, vDst);

		if (fDist &gt; 5.f &amp;&amp; m_iState &amp; STATE_IDLE) { m_iState = STATE_WALK; }
		else if (fDist &lt; 2.5f &amp;&amp; !m_bExplode) { m_bExplode = true; m_iState = STATE_EXPLODE; }
	}
	else {
		vDst = m_pYggdrasil-&gt;Get_Transform()-&gt;Get_Info(CTransform::INFO_POS);

		fDist = XMVectorGetX(XMVector3Length(vDst - vSrc));
		fAngle = CCalculator::LookAtAngle(vSrc, vDst);

		if (fDist &gt;= 9.f &amp;&amp; m_iState &amp; STATE_IDLE) { m_iState = STATE_WALK; }
		else if (fDist &lt; 9.f &amp;&amp; !m_bExplode) { m_bExplode = true; m_iState = STATE_EXPLODE; }
	}

	if (!m_bExplode) { m_pTransformCom-&gt;Turn_RotationY(fAngle, fTimeDelta); }

	m_pTransformCom-&gt;RotationSlerp(fTimeDelta);
}
</code></pre>
</details><h3 id="spawner--야간-몬스터-스폰">Spawner — 야간 몬스터 스폰</h3>
<p>Spawner는 밤이 되면 일정 주기로 몬스터를 생성합니다.
<code>Priority_Update_GameObject</code>에서 누적 시간이 스폰 딜레이를 넘으면, 미리 정해 둔 스폰 지점 중 하나를 무작위로 골라 Seekling 또는 Bombling을 생성해 배치합니다.</p>
<details class="code-block">
<summary>Spawner.cpp <span class="file-badge">스폰 주기·랜덤 배치</span></summary><pre><code class="language-cpp">HRESULT CSpawner::Priority_Update_GameObject(const _float&amp; fTimeDelta) {
	if (m_bDead) { return E_FAIL; }

	m_fTimeAcc += fTimeDelta;

	if (m_fTimeAcc &gt;= m_fSpawnDelay) {
		m_fTimeAcc = 0.f;
		_uint iRndPoint = rand() % (m_iNumSpawnPoints * 6) % m_iNumSpawnPoints;
		CGameObject* pGameObject = { nullptr };
		
		switch (rand() % 2) {
			case 0: {
				pGameObject = m_pGameInstance-&gt;Add_GameObject_To_Layer(LEVEL_GAMEPLAY, L&quot;Layer_Night_Monster&quot;, L&quot;Proto_GameObject_Bombling&quot;);
				NULL_CHECK_RETURN(pGameObject, L&quot;Failed to Add GameObject(Bombling)&quot;, E_FAIL);
				break;
			}
			case 1: {
				pGameObject = m_pGameInstance-&gt;Add_GameObject_To_Layer(LEVEL_GAMEPLAY, L&quot;Layer_Night_Monster&quot;, L&quot;Proto_GameObject_Seekling&quot;);
				NULL_CHECK_RETURN(pGameObject, L&quot;Failed to Add GameObject(Bombling)&quot;, E_FAIL);
				break;
			}
		}
		static_cast&lt;CEntity*&gt;(pGameObject)-&gt;Set_Pos(m_SpawnPoints[iRndPoint].x, m_SpawnPoints[iRndPoint].y, m_SpawnPoints[iRndPoint].z);
	}

	return S_OK;
}

HRESULT CSpawner::Initialize_GameObject(void* pArg) {
m_iNumSpawnPoints = 3;
m_SpawnPoints = new _float4[m_iNumSpawnPoints];
m_SpawnPoints[0] = _float4(-60.f, 0.f, 40.f, 1.f);
m_SpawnPoints[1] = _float4(60.f, 0.f, 40.f, 1.f);
m_SpawnPoints[2] = _float4(0.f, 0.f, -65.f, 1.f);
m_fSpawnDelay = 5.f;

	return S_OK;
}
</code></pre>
</details><h2 id="렌더링-파이프라인">렌더링 파이프라인</h2>
<h3 id="디퍼드-렌더링">디퍼드 렌더링</h3>
<p>렌더러는 오브젝트를 렌더 그룹별로 분류해 패스 순서대로 그리는 디퍼드 렌더링 구조입니다.
<code>Draw_Renderer</code>는 그림자 → 논블렌드(디퓨즈/노멀/뎁스 MRT) → 라이팅 → 최종 합성 → 블렌드 → UI 순으로 패스를 실행합니다.
반투명 오브젝트(<code>RENDER_BLEND</code>)는 그리기 전에 카메라와의 깊이를 기준으로 정렬해 알파 합성 순서가 올바르게 유지되도록 합니다.</p>
<details class="code-block">
<summary>Renderer.cpp — Draw_Renderer <span class="file-badge">디퍼드 렌더 패스</span></summary><pre><code class="language-cpp">HRESULT CRenderer::Draw_Renderer() {
    FAILED_CHECK_RETURN(Render_Priority(), L&quot;Failed to Excute : Render_Priority&quot;, E_FAIL);
    FAILED_CHECK_RETURN(Render_Shadow(), L&quot;Failed to Excute : Render_Shadow&quot;, E_FAIL);
    FAILED_CHECK_RETURN(Render_Height(), L&quot;Failed to Excute : Render_Height&quot;, E_FAIL);
    FAILED_CHECK_RETURN(Render_NonBlend(), L&quot;Failed to Excute : Render_NonBlend&quot;, E_FAIL);
    FAILED_CHECK_RETURN(Render_Lights(), L&quot;Failed to Excute : Render_Lights&quot;, E_FAIL);
    FAILED_CHECK_RETURN(Render_Final(), L&quot;Failed to Excute : Render_Final&quot;, E_FAIL);
    FAILED_CHECK_RETURN(Render_NonLight(), L&quot;Failed to Excute : Render_NonLight&quot;, E_FAIL);
    FAILED_CHECK_RETURN(Render_Blend(), L&quot;Failed to Excute : Render_Blend&quot;, E_FAIL);
    FAILED_CHECK_RETURN(Render_UI(), L&quot;Failed to Excute : Render_UI&quot;, E_FAIL);

#ifdef _DEBUG
//FAILED_CHECK_RETURN(Render_Debug(), L&quot;Failed to Excute : Render_Debug&quot;, E_FAIL);
#endif

    return S_OK;
}

HRESULT CRenderer::Render_NonBlend() {
FAILED_CHECK_RETURN(m_pGameInstance-&gt;Begin_MultiRenderTarget(L&quot;MRT_GameObjects&quot;), L&quot;Failed to Excute : Begin_MultiRenderTarget&quot;, E_FAIL);

    for (auto&amp; pGameObject : m_RenderGameObjects[RENDER_NONBLEND]) { if (pGameObject) { pGameObject-&gt;Render_GameObject(); Safe_Release(pGameObject); } }
    m_RenderGameObjects[RENDER_NONBLEND].clear();

    FAILED_CHECK_RETURN(m_pGameInstance-&gt;End_MultiRenderTarget(), L&quot;Failed to Excute : End_MultiRenderTarget&quot;, E_FAIL);

    return S_OK;
}

HRESULT CRenderer::Render_Blend() {
m_RenderGameObjects[RENDER_BLEND].sort([](CGameObject* pSrc, CGameObject* pDst)-&gt;_bool { return static_cast&lt;CBlendObject*&gt;(pSrc)-&gt;Get_Depth() &gt; static_cast&lt;CBlendObject*&gt;(pDst)-&gt;Get_Depth(); });

    for (auto&amp; pGameObject : m_RenderGameObjects[RENDER_BLEND]) { if (pGameObject) { pGameObject-&gt;Render_GameObject(); Safe_Release(pGameObject); } }
    m_RenderGameObjects[RENDER_BLEND].clear();

    return S_OK;
}
</code></pre>
</details><h3 id="스키닝-애니메이션-셰이더">스키닝 애니메이션 셰이더</h3>
<p>캐릭터 메시의 애니메이션은 GPU 스키닝으로 처리합니다.
정점 셰이더에서 각 정점의 본 인덱스(<code>vBlendIndex</code>)와 가중치(<code>vBlendWeight</code>)로 본 행렬을 가중 합산해 최종 본 행렬을 만든 뒤 정점을 변환합니다.
네 번째 가중치는 1에서 나머지 세 가중치의 합을 뺀 값으로 계산합니다.</p>
<details class="code-block">
<summary>Shader_VtxAnimMesh.hlsl — VS_MAIN <span class="file-badge">GPU 스키닝 정점 셰이더</span></summary><pre><code class="language-hlsl">struct VS_IN {
    float3 vPosition : POSITION;
    float3 vNormal : NORMAL;
    float2 vTexCoord : TEXCOORD0;
    float3 vTangent : TANGENT;
    uint4 vBlendIndex : BLENDINDEX;
    float4 vBlendWeight : BLENDWEIGHT;
};

struct VS_OUT {
float4 vPosition : SV_POSITION;
float4 vNormal : NORMAL;
float2 vTexCoord : TEXCOORD0;
float4 vWorldPos : TEXCOORD1;
float4 vProjPos : TEXCOORD2;
};

VS_OUT VS_MAIN(VS_IN In) {
VS_OUT Out = (VS_OUT)0;

    float fWeightW = 1.f - (In.vBlendWeight.x + In.vBlendWeight.y + In.vBlendWeight.z);

    matrix BoneMatrix = g_BoneMatrices[In.vBlendIndex.x] * In.vBlendWeight.x + g_BoneMatrices[In.vBlendIndex.y] * In.vBlendWeight.y + g_BoneMatrices[In.vBlendIndex.z] * In.vBlendWeight.z + g_BoneMatrices[In.vBlendIndex.w] * fWeightW;

    vector vPosition = mul(float4(In.vPosition, 1.f), BoneMatrix);
    vector vNormal = mul(float4(In.vNormal, 0.f), BoneMatrix);

    matrix matWV, matWVP;

    matWV = mul(g_WorldMatrix, g_ViewMatrix);
    matWVP = mul(matWV, g_ProjMatrix);
    vPosition = mul(vPosition, matWVP);

    Out.vPosition = vPosition;
    Out.vNormal = mul(vNormal, g_WorldMatrix);
    Out.vTexCoord = In.vTexCoord;
    Out.vWorldPos = mul(float4(In.vPosition, 1.f), g_WorldMatrix);
    Out.vProjPos = Out.vPosition;

    return Out;
}
</code></pre>
</details><h3 id="디졸브-이펙트">디졸브 이펙트</h3>
<p>몬스터가 죽으면 노이즈 텍스처 기반 디졸브로 사라지는 효과를 픽셀 셰이더에서 처리합니다.
<code>smoothstep</code>으로 디졸브 경계를 계산하고, 경계 부근에 테두리 색을 더해 불타는 듯한 가장자리를 표현합니다.
임계값을 시간에 따라 올려 점점 사라지게 합니다.</p>
<details class="code-block">
<summary>Shader_VtxAnimMesh.hlsl — PS_MAIN_DISSOLVE <span class="file-badge">디졸브 픽셀 셰이더</span></summary><pre><code class="language-hlsl">PS_OUT PS_MAIN_DISSOLVE(PS_IN In) {
    PS_OUT Out = (PS_OUT)0;

    vector vMtrlDiffuse = g_DiffuseTexture.Sample(LinearSampler, In.vTexCoord);
    float fNoise = g_NoiseTexture.Sample(LinearSampler, In.vTexCoord).r;
    
    if (vMtrlDiffuse.a &lt;= 0.f) { discard; }
    
    float fDissolveFactor = smoothstep(g_fDissolveThreshold - g_fEdgeThickness, g_fDissolveThreshold, fNoise);
    
    vMtrlDiffuse.a *= fDissolveFactor;
    
    if (fDissolveFactor &gt; 0.f &amp;&amp; fDissolveFactor &lt; 1.f) { vMtrlDiffuse.rgb += g_vEdgeColor.rgb * (1.f - fDissolveFactor); }
    else if (fDissolveFactor &lt;= 0.f) { discard; }
    
    Out.vDiffuse = vMtrlDiffuse;
    Out.vNormal = vector(In.vNormal.xyz * 0.5f + 0.5f, 0.f);
    Out.vDepth = vector(In.vProjPos.z / In.vProjPos.w, In.vProjPos.w / g_vNearFarZ.y, 0.f, 0.f);
    
    return Out;
}
</code></pre>
</details>' WHERE path = '/directx/personal/tribes_of_midgard/' AND html = '' AND version = 1;
INSERT OR IGNORE INTO pages (path, title, source, meta, html, published, sort) VALUES ('/directx/team/tales_of_arise/', 'Tales of Arise 모작 (DirectX11)', '---
title: Tales of Arise 모작 (DirectX11)
menu: Tales of Arise 모작
thumbnail: /media/thumbnails/tales_of_arise.webp
subtitle: DirectX11 프레임워크 기반 액션 RPG 팀 프로젝트
youtube_id: jXNTBYpz7aw
period: 2024.12.06 ~ 2025.02.21 (약 2개월 반)
members: 6인 (한규만[팀장], 홍우석, 김은수, 황권선, 이성호, 김환영)
role: UI, 사운드 매니저
tech: [C++, DirectX11, FMOD, HLSL]
github: https://github.com/Pyke-Lee/FinalTeamProject
---

## 프로젝트 개요

3D 액션 RPG Tales of Arise를 DirectX11로 모작한 팀 프로젝트입니다.
6인이 함께 진행했으며, 자체 제작한 DirectX11 프레임워크(GameObject–Component 구조, 프로토타입 클론 방식) 위에 게임을 구현했습니다.
저는 이 프로젝트에서 **UI 전반과 사운드 매니저**를 담당했습니다.

전투 HUD와 인게임 메뉴, 요리·상점·여관 등의 상호작용 UI, 별 잡기(StarCatch) 미니게임을 만들었고, 음식·장비 버프를 통합 관리하는 버프 매니저와 FMOD 기반 사운드 매니저도 구현했습니다.

## UI 아키텍처

UI는 크게 두 갈래로 나뉩니다. 화면 단위 UI 오브젝트는 엔진의 `CUI`(→ `CGameObject`)를 상속받아 프로토타입 복제 방식으로 생성하고, UI 안의 개별 버튼은 추상 클래스 `CButton`을 상속받아 만듭니다.
각 UI는 `Opening_Routine` / `Closing_Routine`으로 열고 닫으며, `Priority_Update`에서 입력, `Update` / `Late_Update`에서 상태 갱신, `Render`에서 셰이더 기반 렌더링을 처리합니다.

### 버튼 베이스 클래스

`CButton`은 모든 버튼의 공통 동작을 정의하는 추상 클래스입니다.
위치·크기·중심·혼합색을 담은 `UI_BUTTON_DESC`로 초기화하며, 마우스가 버튼 영역 안에 있는지 판정하는 호버 로직(`IsPosInRect`)과 선택 시 강조 테두리를 그리는 `Render_Hilights`를 공통으로 제공합니다.
`Select` / `IsSelected` / `Interect`는 가상 함수로 두어 파생 버튼이 각자 동작을 구현하도록 했습니다.

<details class="code-block">
<summary>Button.h <span class="file-badge">버튼 추상 베이스 클래스</span></summary>

```cpp
#pragma once
#include "Client_Defines.h"
#include "Base.h"
#include "Transform.h"
#include "CustomFont.h"

BEGIN(Engine)
class CGameInstance;
class CVIBuffer_Rect;
class CTexture;
class CShader;
END

BEGIN(Client)

class CButton abstract : public CBase {
public:
struct UI_BUTTON_DESC {
_float2 vPos = { 0.f, 0.f };
_float2 vCenter = { 0.f, 0.f };
_float2 vSize = { 0.f, 0.f };
_float4 vMixColor = { 1.f, 1.f, 1.f, 1.f };
};

protected:
explicit CButton(ID3D11Device* pDevice, ID3D11DeviceContext* pContext);
virtual ~CButton() = default;

public:
_bool							IsHovered();
void							Update_Angle(const _float& fAngle) { m_fAngle = fAngle; }
virtual void					Select() { }
virtual _bool					IsSelected() { return false; }
virtual void					Interect() { }

public:
virtual void					Priority_Update(const _float& fTimeDelta);
virtual void					Update(const _float& fTimeDelta);
virtual void					Late_Update(const _float& fTimeDelta);
virtual HRESULT					Render();

protected:
virtual HRESULT					Initialize(void* pArg);

protected:
virtual void					Free() override;

protected:
_bool							IsPosInRect();
void							Add_Component(const _uint& iLevelIndex, const _wstring& strPrototypeTag, CComponent** ppOut, void* pArg = nullptr);
HRESULT							Render_Hilights(const _bool& bSelect);

protected:
ID3D11Device*					m_pDevice = { nullptr };
ID3D11DeviceContext*			m_pContext = { nullptr };

	Engine::CGameInstance*			m_pGameInstance = { nullptr };
	Engine::CVIBuffer_Rect*			m_pBufferCom = { nullptr };
	Engine::CTransform*				m_pTransformCom = { nullptr };
	Engine::CTexture*				m_pSelectTextureCom[2] = { nullptr };
	Engine::CShader*				m_pShaderCom = { nullptr };

	_float4x4						m_ViewMatrix = { }, m_ProjMatrix = { };

	_float2							m_vCenter = { 0.f, 0.f };
	_float2							m_vSize = { 0.f, 0.f };

	_float4							m_vMixColor = { 1.f, 1.f, 1.f, 1.f };
	_float4							m_vHilightColor = { 1.f, 1.f, 1.f, 1.f };
	_float							m_fAlpha = { 1.f };
	_float							m_fAngle = { 0.f };

	_float2							m_vTextureSize = { 1920.f, 1080.f };
	_float2							m_vRenderSize = { 1920.f, 1080.f };
	_float2							m_vBorderSize = { 1.f, 1.f };
};

END
```

</details>

`Initialize`에서는 Transform·버퍼·셰이더·선택 텍스처 컴포넌트를 붙이고, 윈도우 좌표를 화면 중심 기준(`(x - 화면너비/2)`, `(-y + 화면높이/2)`)으로 변환한 뒤 직교 투영 행렬을 설정합니다.
`IsPosInRect`는 버튼의 사각 경계와 마우스 좌표를 비교해 호버 여부를 반환하고, `Render_Hilights`는 선택된 버튼에만 프레임 텍스처와 강조색(`m_vHilightColor`)을 알파 블렌딩으로 덧그립니다.

<details class="code-block">
<summary>Button.cpp <span class="file-badge">버튼 공통 로직 구현</span></summary>

```cpp
#include "stdafx.h"
#include "Button.h"
#include "GameInstance.h"
#include "VIBuffer_Rect.h"

CButton::CButton(ID3D11Device* pDevice, ID3D11DeviceContext* pContext) {
m_pDevice = pDevice;
Safe_AddRef(m_pDevice);

	m_pContext = pContext;
	Safe_AddRef(m_pContext);

	m_pGameInstance = CGameInstance::GetInstance();
	Safe_AddRef(m_pGameInstance);
}

_bool CButton::IsHovered() {
return IsPosInRect();
}

void CButton::Priority_Update(const _float& fTimeDelta) {
}

void CButton::Update(const _float& fTimeDelta) {
}

void CButton::Late_Update(const _float& fTimeDelta) {
}

HRESULT CButton::Render() {
return S_OK;
}

HRESULT CButton::Initialize(void* pArg) {
if (pArg) {
UI_BUTTON_DESC* pDesc = static_cast<UI_BUTTON_DESC*>(pArg);

		m_vCenter = pDesc->vPos + pDesc->vCenter;
		m_vSize = pDesc->vSize;
		m_vMixColor = pDesc->vMixColor;
	}

	m_pTransformCom = CTransform::Create(m_pDevice, m_pContext);
	NULL_CHECK_RETURN(m_pTransformCom, E_FAIL);

	Add_Component(LEVEL_STATIC, L"Prototype_Component_VIBuffer_Rect", reinterpret_cast<CComponent**>(&m_pBufferCom));
	Add_Component(LEVEL_STATIC, L"Prototype_Component_Shader_VtxPosTex", reinterpret_cast<CComponent**>(&m_pShaderCom));
	Add_Component(LEVEL_STATIC, L"Prototype_Component_Texture_UI_Menu_Select", reinterpret_cast<CComponent**>(&m_pSelectTextureCom[0]));
	Add_Component(LEVEL_STATIC, L"Prototype_Component_Texture_UI_Frame", reinterpret_cast<CComponent**>(&m_pSelectTextureCom[1]));

	m_pTransformCom->Set_Pos(_float4((m_vCenter.x - (g_iWinSizeX >> 1)), (-m_vCenter.y + (g_iWinSizeY >> 1)), 0.f, 1.f));
	m_pTransformCom->Set_Scaling(m_vSize.x, m_vSize.y, 1.f);

	_uint iNumViewports = { 1 };
	D3D11_VIEWPORT ViewportDesc = { };
	ZeroMemory(&ViewportDesc, sizeof(D3D11_VIEWPORT));
	m_pContext->RSGetViewports(&iNumViewports, &ViewportDesc);

	m_ViewMatrix = XMMatrixIdentity();
	m_ProjMatrix = XMMatrixOrthographicLH(ViewportDesc.Width, ViewportDesc.Height, 0.f, 1.f);

	m_vHilightColor = { (236.f / 255.f), (208.f / 255.f), (91.f / 255.f), 1.f };

	m_vTextureSize = { 128.f, 32.f };
	m_vRenderSize = m_vSize;
	m_vBorderSize = { 1.f, 1.f };

	return S_OK;
}

void CButton::Free() {
Safe_Release(m_pBufferCom);
Safe_Release(m_pTransformCom);
for (_uint i = 0; i < 2; ++i) { Safe_Release(m_pSelectTextureCom[i]); }
Safe_Release(m_pShaderCom);

	Safe_Release(m_pGameInstance);
	Safe_Release(m_pContext);
	Safe_Release(m_pDevice);
}

_bool CButton::IsPosInRect() {
_float fLeft = { 0.f }, fRight = { 0.f }, fTop = { 0.f }, fBottom = { 0.f };

	fLeft = m_vCenter.x - (m_vSize.x * 0.5f);
	fRight = m_vCenter.x + (m_vSize.x * 0.5f);
	fTop = m_vCenter.y - (m_vSize.y * 0.5f);
	fBottom = m_vCenter.y + (m_vSize.y * 0.5f);

	_float2 vMousePos = m_pGameInstance->Get_MousePos();

	if (fLeft < vMousePos.x && vMousePos.x < fRight && fTop < vMousePos.y && vMousePos.y < fBottom) { return true; }

	return false;
}

void CButton::Add_Component(const _uint& iLevelIndex, const _wstring& strPrototypeTag, CComponent** ppOut, void* pArg) {
CComponent* pComponent = m_pGameInstance->Clone_Component(iLevelIndex, strPrototypeTag, pArg);
NULL_CHECK(pComponent);

	*ppOut = pComponent;
}

HRESULT CButton::Render_Hilights(const _bool& bSelect) {
if (!bSelect) { return S_OK; }

	FAILED_CHECK_RETURN(m_pTransformCom->Bind_ShaderResource(m_pShaderCom, "g_WorldMatrix"), E_FAIL);
	FAILED_CHECK_RETURN(m_pShaderCom->Bind_Matrix("g_ViewMatrix", &m_ViewMatrix), E_FAIL);
	FAILED_CHECK_RETURN(m_pShaderCom->Bind_Matrix("g_ProjMatrix", &m_ProjMatrix), E_FAIL);

	if (abs(m_vSize.x - m_vSize.y) >= 2.f * min(abs(m_vSize.x), abs(m_vSize.y))) { FAILED_CHECK_RETURN(m_pSelectTextureCom[1]->Bind_ShaderResource(m_pShaderCom, "g_DiffuseTexture", 4), E_FAIL); }
	else { FAILED_CHECK_RETURN(m_pSelectTextureCom[1]->Bind_ShaderResource(m_pShaderCom, "g_DiffuseTexture", 3), E_FAIL); }

	FAILED_CHECK_RETURN(m_pShaderCom->Bind_RawValue("g_vFirstColor", &Colors::White, sizeof(_float4)), E_FAIL);

	m_fAlpha = 0.25f;
	FAILED_CHECK_RETURN(m_pShaderCom->Bind_RawValue("g_fAlpha", &m_fAlpha, sizeof(_float)), E_FAIL);

	FAILED_CHECK_RETURN(m_pShaderCom->Bind_RawValue("g_vTextureFullSize", &m_vTextureSize, sizeof(_float2)), E_FAIL);
	FAILED_CHECK_RETURN(m_pShaderCom->Bind_RawValue("g_vTexturePieceSize", &m_vRenderSize, sizeof(_float2)), E_FAIL);
	FAILED_CHECK_RETURN(m_pShaderCom->Bind_RawValue("g_vTextureIndex", &m_vBorderSize, sizeof(_float2)), E_FAIL);

	FAILED_CHECK_RETURN(m_pShaderCom->Begin(12), E_FAIL);
	FAILED_CHECK_RETURN(m_pBufferCom->Bind_Buffers(), E_FAIL);
	FAILED_CHECK_RETURN(m_pBufferCom->Render(), E_FAIL);

	FAILED_CHECK_RETURN(m_pSelectTextureCom[0]->Bind_ShaderResource(m_pShaderCom, "g_DiffuseTexture", 0), E_FAIL);

	FAILED_CHECK_RETURN(m_pShaderCom->Bind_RawValue("g_vFirstColor", &m_vHilightColor, sizeof(_float4)), E_FAIL);

	m_fAlpha = 1.f;
	FAILED_CHECK_RETURN(m_pShaderCom->Bind_RawValue("g_fAlpha", &m_fAlpha, sizeof(_float)), E_FAIL);
	FAILED_CHECK_RETURN(m_pShaderCom->Bind_RawValue("g_fAngle", &m_fAngle, sizeof(_float)), E_FAIL);

	_float2 vSize = m_pSelectTextureCom[0]->Get_TextureSize(0);
	_float fAspect = vSize.x / vSize.y;

	FAILED_CHECK_RETURN(m_pShaderCom->Bind_RawValue("g_fAspect", &fAspect, sizeof(_float)), E_FAIL);

	FAILED_CHECK_RETURN(m_pShaderCom->Begin(9), E_FAIL);
	FAILED_CHECK_RETURN(m_pBufferCom->Bind_Buffers(), E_FAIL);
	FAILED_CHECK_RETURN(m_pBufferCom->Render(), E_FAIL);

	return S_OK;
}
```

</details>

## 전투 HUD

전투 UI는 현재 조작 중인 플레이어의 체력 게이지와 타깃으로 지정된 몬스터의 머리 위 체력 바를 그립니다.
핵심은 3D 월드에 있는 캐릭터의 위치를 스크린 좌표로 투영해 2D UI를 정확한 자리에 올리는 것입니다.

`ControlledPlayerInfo`는 플레이어의 월드 행렬에 뷰·투영 행렬을 곱해 클립 공간 좌표를 구하고, w로 나눠 NDC로 바꾼 뒤 뷰포트 크기로 스크린 좌표를 계산합니다.
`TargetMonsterInfo`는 먼저 타깃의 콜라이더 타입(AABB/OBB/Sphere)에 맞게 절두체 컬링을 해 화면 밖 대상을 걸러내고, 바운딩 높이(`vExtents.y`)만큼 올린 위치를 투영해 체력 바를 머리 위에 배치합니다.
두 함수 모두 체력 바가 갑자기 바뀌지 않도록 표시용 체력(`m_fPlayerHp`, `m_fTargetHp`)이 실제 비율을 따라가게 보간하며, 증가할 때는 빠르게(×0.5), 감소할 때는 느리게(×0.3) 따라갑니다.

<details class="code-block">
<summary>UI_Battle.cpp <span class="file-badge">HP 바 월드→스크린 투영 (발췌)</span></summary>

```cpp
HRESULT CUI_Battle::ControlledPlayerInfo(const _float& fTimeDelta) {
	_matrix WVPMatrix = PLAYERMANAGER->Get_pControledCombatPlayer()->Get_WorldMatrix() * m_pGameInstance->Get_TransformMatrix(CPipeLine::D3DTS_VIEW) * m_pGameInstance->Get_TransformMatrix(CPipeLine::D3DTS_PROJ);
	XMVECTOR vPos = WVPMatrix.r[3];
	vPos /= vPos.m128_f32[3];

	_uint iNumViewports = { 1 };
	D3D11_VIEWPORT Desc = { };
	m_pContext->RSGetViewports(&iNumViewports, &Desc);

	m_vPos.x = ((vPos.m128_f32[0] + 1.f) * 0.5f) * Desc.Width + Desc.TopLeftX;
	m_vPos.y = ((1.f - vPos.m128_f32[1]) * 0.5f) * Desc.Height + Desc.TopLeftY;

	m_pSubTransformCom[0]->Set_ProjPos(m_vPos);
	m_pSubTransformCom[5]->Set_ProjPos(_float2(m_vPos.x - 132.f, m_vPos.y - 6.f));

	_float fRatio = { 0.f };
	if (PLAYERMANAGER->Get_pControledCombatPlayer()) { fRatio = PLAYERMANAGER->Get_pControledCombatPlayer()->Get_HpRatio(); }
	if (m_fPlayerHp < fRatio) { 
		m_fPlayerHp += fTimeDelta * 0.5f;
		if (fRatio < m_fPlayerHp) { m_fPlayerHp = fRatio; }
	}
	else if (m_fPlayerHp > fRatio) {
		m_fPlayerHp -= fTimeDelta * 0.3f;
		if (m_fPlayerHp < fRatio) { m_fPlayerHp = fRatio; }
	}

	return S_OK;
}

HRESULT CUI_Battle::TargetMonsterInfo(const _float& fTimeDelta) {
CCharacter* pTarget = PLAYERMANAGER->Get_pControledCombatPlayer()->Get_Target();
if (!pTarget || pTarget->Get_Dead() || !pTarget->Get_Render()) { m_bTargetRender = false; return S_OK; }

	CBounding* pBounding = pTarget->Get_pActorCollider()->Get_pBounding();
	switch (pTarget->Get_pActorCollider()->Get_Type()) {
		case CCollider::TYPE_AABB:
			if (!m_pGameInstance->Get_CullingFrustumPt()->Intersects(*static_cast<CBounding_AABB*>(pBounding)->Get_Desc())) { m_bTargetRender = false; return S_OK; }
			break;

		case CCollider::TYPE_OBB:
  			if (!m_pGameInstance->Get_CullingFrustumPt()->Intersects(*static_cast<CBounding_OBB*>(pBounding)->Get_Desc())) { m_bTargetRender = false; return S_OK; }
			break;

		case CCollider::TYPE_SPHERE:
			if (!m_pGameInstance->Get_CullingFrustumPt()->Intersects(*static_cast<CBounding_Sphere*>(pBounding)->Get_Desc())) { m_bTargetRender = false; return S_OK; }
			break;
	}

	_float3 vExtents = pTarget->Get_pActorCollider()->Get_vExtent();

	_matrix WorldMatrix = pTarget->Get_WorldMatrix();
	_matrix VPMatrix = m_pGameInstance->Get_TransformMatrix(CPipeLine::D3DTS_VIEW) * m_pGameInstance->Get_TransformMatrix(CPipeLine::D3DTS_PROJ);
	XMVECTOR vPos = WorldMatrix.r[3];
	XMVECTOR vPos2 = vPos;
	vPos.m128_f32[1] += vExtents.y;
	vPos = XMVector4Transform(vPos, VPMatrix);
	vPos /= vPos.m128_f32[3];

	vPos2.m128_f32[1] += vExtents.y * 2.f;
	vPos2 = XMVector4Transform(vPos2, VPMatrix);
	vPos2 /= vPos2.m128_f32[3];

	_uint iNumViewports = { 1 };
	D3D11_VIEWPORT Desc = { };
	m_pContext->RSGetViewports(&iNumViewports, &Desc);

	_float2 vTargetPos = { 0.f, 0.f }, vHpPos = { 0.f, 0.f };

	vTargetPos.x = ((vPos.m128_f32[0] + 1.f) * 0.5f) * Desc.Width + Desc.TopLeftX;
	vTargetPos.y = (((1.f - vPos.m128_f32[1]) * 0.5f) * Desc.Height + Desc.TopLeftY);

	vHpPos.x = ((vPos2.m128_f32[0] + 1.f) * 0.5f) * Desc.Width + Desc.TopLeftX + 75.f;
	vHpPos.y = (((1.f - vPos2.m128_f32[1]) * 0.5f) * Desc.Height + Desc.TopLeftY);

	m_pSubTransformCom[3]->Set_ProjPos(vTargetPos);
	m_pSubTransformCom[4]->Set_ProjPos(vHpPos);

	_float fRatio = pTarget ? pTarget->Get_HpRatio() : 0.f;
	if (m_fTargetHp < fRatio) {
		m_fTargetHp += fTimeDelta * 0.5f;
		if (fRatio < m_fTargetHp) { m_fTargetHp = fRatio; }
	}
	else if (m_fTargetHp > fRatio) {
		m_fTargetHp -= fTimeDelta * 0.3f;
		if (m_fTargetHp < fRatio) { m_fTargetHp = fRatio; }
	}

	m_bTargetRender = true;

	m_vTarget = vTargetPos;

	return S_OK;
}
```

</details>

## 요리 UI

요리 UI는 학습한 레시피를 카테고리별로 정렬해 버튼으로 보여 주고, 조리할 때 별 잡기 미니게임의 성공 횟수에 비례해 버프를 적용합니다.

`Sort_Recipes`는 레시피 매니저에서 학습한 레시피를 카테고리별(`iIndex == -1`이면 전체)로 모아 정렬 맵에 담고, 스크롤 목록에 표시할 버튼 수(최대 8개)를 정한 뒤 화면에 바인딩합니다.
`Update_Recipes`는 스크롤 방향(`bCheck`)에 따라 피벗 인덱스를 옮겨 표시 목록을 갱신하고, 목록 끝에 닿으면 처음으로 순환합니다.

<details class="code-block">
<summary>UI_Food.cpp <span class="file-badge">레시피 정렬·스크롤 (발췌)</span></summary>

```cpp
HRESULT CUI_Food::Update_Recipes(const _bool& bCheck) {
	auto iter = m_pRecipes.begin();
	if (bCheck) {
		++m_iPivotIndex;
		if (m_iPivotIndex > (_int)m_pRecipes.size() - m_pRecipeBtn[0]->Get_MaxIndex()) { m_iPivotIndex = 0; }
	}
	else {
		--m_iPivotIndex;
		if (m_iPivotIndex < 0) { m_iPivotIndex = (_int)m_pRecipes.size() - m_pRecipeBtn[0]->Get_MaxIndex(); }
	}
	advance(iter, m_iPivotIndex);

	for (_uint i = 0; i < m_pRecipeBtn[0]->Get_MaxIndex(); ++i) {
		CButton_Recipe::UI_BUTTON_RECIPE_DESC Desc = { };

		Desc.strRecipeTag = iter->first;
		Desc.pBoundRecipe = iter->second;
		m_pRecipeBtn[i]->Bind_Recipe(&Desc);

		if (iter != m_pRecipes.end()) { ++iter; }
	}

	return S_OK;
}

HRESULT CUI_Food::Sort_Recipes(const _int& iIndex) {
for (auto& MyPair : m_pRecipes) { Safe_Release(MyPair.second); }
m_pRecipes.clear();

	if (iIndex == -1) { for (_uint i = 0; i < CRecipe::RECIPE_END; ++i) { for (auto& MyPair : *RECIPE_MANAGER->Get_LearnedRecipes(i)) { m_pRecipes.emplace(MyPair); Safe_AddRef(MyPair.second); } } }
	else { for (auto& MyPair : *RECIPE_MANAGER->Get_LearnedRecipes(iIndex)) { m_pRecipes.emplace(MyPair); Safe_AddRef(MyPair.second); } }

	m_iSelectRecipe = 0;
	m_pRecipeBtn[0]->Set_MaxIndex((_uint)m_pRecipes.size() >= 8 ? 8 : (_uint)m_pRecipes.size());
	m_pRecipeBtn[m_iSelectRecipe]->Select();
	m_iRecipeIndex = 0;
	m_iPivotIndex = 0;

	_uint iNumRecipes = m_pRecipeBtn[0]->Get_MaxIndex();
	if (iNumRecipes > 8) { iNumRecipes = 8; }
	auto iter = m_pRecipes.begin();
	for (_uint i = 0; i < iNumRecipes; ++i) {
		CButton_Recipe::UI_BUTTON_RECIPE_DESC Desc = { };

		Desc.strRecipeTag = iter->first;
		Desc.pBoundRecipe = iter->second;
		m_pRecipeBtn[i]->Bind_Recipe(&Desc);

		if (iter != m_pRecipes.end()) { ++iter; }
	}

	return S_OK;
}
```

</details>

`Apply_Buff`는 미니게임 성공 횟수(`iIndex`)를 받아, 선택한 레시피의 버프 타입(최대체력·공격력·방어력·관통)에 따라 효과량을 `0.2 × 성공 횟수` 비율로 계산합니다.
계산한 버프 정보를 버프 매니저에 넘겨 적용하고, 재료를 차감한 뒤 페이드·대사 연출과 함께 관련 UI를 닫습니다.

<details class="code-block">
<summary>UI_Food.cpp <span class="file-badge">버프 적용 (발췌)</span></summary>

```cpp
void CUI_Food::Apply_Buff(const _uint& iIndex) {
	m_pRecipeBtn[m_iSelectRecipe]->Deduct_Cooking_Ingredients();

	BUFF_INFO Buff = { };

	Buff.fDuration = m_pRecipeBtn[m_iSelectRecipe]->Get_Duration() * 60.f;

	switch (m_pRecipeBtn[m_iSelectRecipe]->Get_BuffType()) {
		case CRecipe::BUFF_MAXHP:
			Buff.iMaxHp = static_cast<_uint>(m_pRecipeBtn[m_iSelectRecipe]->Get_BuffEffect() * (0.2f * iIndex));
			break;

		case CRecipe::BUFF_DAMAGE:
			Buff.iDamage = static_cast<_uint>(m_pRecipeBtn[m_iSelectRecipe]->Get_BuffEffect() * (0.2f * iIndex));
			break;

		case CRecipe::BUFF_DEFENSE:
			Buff.iDefense = static_cast<_uint>(m_pRecipeBtn[m_iSelectRecipe]->Get_BuffEffect() * (0.2f * iIndex));
			break;

		case CRecipe::BUFF_PENETRATION:
			Buff.iPenetration = static_cast<_uint>(m_pRecipeBtn[m_iSelectRecipe]->Get_BuffEffect() * (0.2f * iIndex));
			break;
	}

	m_pGameInstance->Play_Sound(SOUND_UI, L"SFX_MapleWhite", 1.f);
	BUFF_MANAGER->Apply_Buff_From_Food(&Buff);

	CFade::FADE_DESC Desc = { };

	Desc.fFadeIn = 0.25f;
	Desc.fLifeTime = 1.5f;
	Desc.fFadeOut = 0.5f;

	Desc.bDialog = true;
	Desc.iSelectedScript = 1;

	Desc.bClose = true;
	Desc.iNumCloseUI = 3;
	Desc.eCloseID[0] = UI_INN;
	Desc.eCloseID[1] = UI_FOOD;
	Desc.eCloseID[2] = UI_STARCATCH;

	FAILED_CHECK(m_pGameInstance->UI_Opening_Routine(UI_FADE, &Desc));
}
```

</details>

## 별 잡기 미니게임

조리 성공도를 결정하는 별 잡기(StarCatch) 미니게임입니다.
게이지 위를 왕복하는 별을 정해진 범위 안에서 멈추면 성공이며, 성공할수록 판정 범위는 좁아지고 별은 빨라져 난이도가 올라갑니다.

`Priority_Update`에서는 프레임 애니메이션(시작·타임·정지·성공·실패)을 상태 기계처럼 전환하고, 고정 상태(`m_bFix[1]`)에서는 별의 위치 비율(`m_fStarRatio`)을 성공 횟수에 비례한 속도로 0과 1 사이에서 왕복시킵니다.
`StarCatchRange`는 성공 횟수가 늘수록 판정 범위(`m_fRange`)를 좁히고, `CheckStarCatch`는 정지 버튼을 누른 순간 별이 중앙 판정 범위 안에 있으면 성공(5회 성공 시 최종 성공), 벗어나 있으면 실패로 처리합니다.

<details class="code-block">
<summary>UI_StarCatch.cpp <span class="file-badge">판정 범위·성공 판정 (발췌)</span></summary>

```cpp
void CUI_StarCatch::StarCatchRange() {
    m_fRange = 0.3f - (0.04f * m_iSuccess);

    m_pSubTransformCom[11]->Set_Scaling(454.f * m_fRange, 44.f, 1.f);
    m_pSubTransformCom[11]->Set_ProjPos(_float2(960.f, 663.f));
}

void CUI_StarCatch::CheckStarCatch() {
if (m_tFrames[TEX_START].bEnable) { return; }

    if (0.5f - (m_fRange * 0.5f) < m_fStarRatio && m_fStarRatio < 0.5f + (m_fRange * 0.5f)) {
        ++m_iSuccess;
        m_bFix[1] = false;
        m_pSubTransformCom[3]->Set_ProjPos(_float2(757.f + (406.f * m_fStarRatio), 663.f));
        m_tFrames[TEX_STOP].bEnable = true;
        m_tFrames[TEX_PLUS].bEnable = true;
        m_tFrames[TEX_PLUS].fTimeAcc = 0.f;
        m_tFrames[TEX_PLUS].iCurrentFrame = 0;
        m_tFrames[TEX_TIME].bEnable = false;
        m_tFrames[TEX_TIME].fTimeAcc = 0.f;
        m_tFrames[TEX_TIME].iCurrentFrame = 0;
        m_eButtonState[BUTTON_STOP] = STATE_DISABLE;
        m_pGameInstance->Play_Sound(SOUND_UI, L"SFX_EnchantStarPerfect", 1.f);
    }
    else {
        m_bFix[1] = false;
        m_tFrames[TEX_FAIL].bEnable = true;
        m_tFrames[TEX_TIME].bEnable = false;
        m_tFrames[TEX_TIME].fTimeAcc = 0.f;
        m_pGameInstance->Play_Sound(SOUND_UI, L"SFX_EnchantStarMiss", 1.f);
        m_pGameInstance->Play_Sound(SOUND_UI, L"SFX_EnchantFail", 1.f);
    }
}
```

</details>

## 버프 매니저

음식·개인·팀·무기·방어구·장신구 등 여러 출처의 버프를 한곳에서 통합 관리하는 싱글톤 매니저입니다.
출처별 버프를 따로 보관하고, 버프가 적용·해제될 때마다 `Calc_Buff_Total`로 플레이어별 총합을 다시 계산합니다.

<details class="code-block">
<summary>Buff_Manager.h <span class="file-badge">버프 매니저 클래스 구조</span></summary>

```cpp
#pragma once
#include "Client_Defines.h"
#include "Base.h"
#include "Player.h"

#define BUFF_MANAGER CBuff_Manager::Get_Instance()

BEGIN(Engine)
class CGameInstance;
END

BEGIN(Client)

class CBuff_Manager final : public CBase {
NO_COPY(CBuff_Manager)

public:
enum BUFF_TYPE { BUFF_FOOD, BUFF_PERSONAL, BUFF_TEAM, BUFF_WEAPON, BUFF_ARMOR, BUFF_ACCESSORY, BUFF_END };

private:
CBuff_Manager() = default;
virtual ~CBuff_Manager() = default;

public:
static CBuff_Manager*						Get_Instance();
static _uint								Destroy_Instance();

public:
HRESULT										Apply_Buff_From_Food(const BUFF_INFO* pInfo);
HRESULT										Apply_Buff_To_Target(const CPlayer::PLAYER_TYPE eType, const BUFF_INFO* pInfo);
HRESULT										Apply_Buff_To_Team(const BUFF_INFO* pInfo);
HRESULT										Equip_Weapon(const CPlayer::PLAYER_TYPE eType, const BUFF_INFO* pInfo);
HRESULT										Equip_Armor(const CPlayer::PLAYER_TYPE eType, const BUFF_INFO* pInfo);
HRESULT										Equip_Accessory(const CPlayer::PLAYER_TYPE eType, const BUFF_INFO* pInfo);

public:
const _uint&								Get_Buff_MaxHp(const CPlayer::PLAYER_TYPE& eType);
const _uint&								Get_Buff_Damage(const CPlayer::PLAYER_TYPE& eType);
const _uint&								Get_Buff_Defense(const CPlayer::PLAYER_TYPE& eType);
const _uint&								Get_Buff_Penetration(const CPlayer::PLAYER_TYPE& eType);
const BUFF_INFO&							Get_Buff_Info(const CPlayer::PLAYER_TYPE& eType);
const BUFF_INFO&							Get_Info_Weapon(const CPlayer::PLAYER_TYPE& eType);
const BUFF_INFO&							Get_Info_Armor(const CPlayer::PLAYER_TYPE& eType);
const BUFF_INFO&							Get_Info_Accessory(const CPlayer::PLAYER_TYPE& eType);
const BUFF_INFO&							Get_Info_Food() { return m_tBuff_Food; }

public:
const _float								Get_Remaining_Food_Buff_Duration_Percent();
const _float								Get_Remaining_Personal_Buff_Duration_Percent(const CPlayer::PLAYER_TYPE& eType);
const _float								Get_Remaining_Team_Buff_Duration_Percent();

public:
void										Clear_Battle_Buff_Target(const CPlayer::PLAYER_TYPE& eType);
void										Clear_Battle_Buff_All();

public:
HRESULT										Update(const _float& fTimeDelta);

public:
HRESULT										Initialize_Buff_Manager();
virtual void								Free() override;

private:
HRESULT										Calc_Buff_Total();

private:
static CBuff_Manager*						m_pInstance;
Engine::CGameInstance*						m_pGameInstance = { nullptr };

	BUFF_INFO									m_tBuff_Food = { };
	BUFF_INFO									m_tBuff_Team = { };
	BUFF_INFO									m_tBuff_Personal[CPlayer::PLAYER_END] = { };

	BUFF_INFO									m_tBuff_Weapon[CPlayer::PLAYER_END] = { };
	BUFF_INFO									m_tBuff_Armor[CPlayer::PLAYER_END] = { };
	BUFF_INFO									m_tBuff_Accessory[CPlayer::PLAYER_END] = { };

	BUFF_INFO									m_tBuff_Total[CPlayer::PLAYER_END] = { };
};

END
```

</details>

`Apply_Buff_From_Food` 등의 적용 함수는 해당 출처 슬롯에 버프 정보를 복사하고 지속 시간을 초기화한 뒤 총합을 다시 계산합니다.
`Update`는 지속 시간이 있는 버프(음식·팀·개인)의 타이머를 전역 타임스케일에 맞춰 줄이고, 만료되면 총합을 다시 계산합니다.
`Calc_Buff_Total`은 이전에 더해 둔 최대체력 버프를 먼저 빼고 만료된 출처를 정리한 뒤, 모든 출처의 스탯을 합산해 플레이어별 총합을 갱신하고 최대체력 증가분을 다시 반영합니다.

<details class="code-block">
<summary>Buff_Manager.cpp <span class="file-badge">버프 합산·갱신 구현</span></summary>

```cpp
#include "stdafx.h"
#include "Buff_Manager.h"
#include "GameInstance.h"
#include "Player_Manager.h"

CBuff_Manager* CBuff_Manager::m_pInstance = { nullptr };

CBuff_Manager* CBuff_Manager::Get_Instance() {
if (!m_pInstance) { m_pInstance = new CBuff_Manager(); m_pInstance->Initialize_Buff_Manager(); }

	return m_pInstance;
}

_uint CBuff_Manager::Destroy_Instance() {
_uint iRefCnt = { 0 };

	if (m_pInstance) {
		iRefCnt = m_pInstance->Release();
		if (iRefCnt == 0) { m_pInstance = nullptr; }
	}

	return iRefCnt;
}

HRESULT CBuff_Manager::Apply_Buff_From_Food(const BUFF_INFO* pInfo) {
memcpy(&m_tBuff_Food, pInfo, sizeof(BUFF_INFO));
m_tBuff_Food.fTimeAcc = m_tBuff_Food.fDuration;

	return Calc_Buff_Total();;
}

HRESULT CBuff_Manager::Apply_Buff_To_Target(const CPlayer::PLAYER_TYPE eType, const BUFF_INFO* pInfo) {
memcpy(&m_tBuff_Personal[eType], pInfo, sizeof(BUFF_INFO));
m_tBuff_Personal[eType].fTimeAcc = m_tBuff_Personal[eType].fDuration;

	return Calc_Buff_Total();;
}

HRESULT CBuff_Manager::Apply_Buff_To_Team(const BUFF_INFO* pInfo) {
memcpy(&m_tBuff_Team, pInfo, sizeof(BUFF_INFO));
m_tBuff_Team.fTimeAcc = m_tBuff_Team.fDuration;

	return Calc_Buff_Total();;
}

HRESULT CBuff_Manager::Equip_Weapon(const CPlayer::PLAYER_TYPE eType, const BUFF_INFO* pInfo) {
memcpy(&m_tBuff_Weapon[eType], pInfo, sizeof(BUFF_INFO));

	return Calc_Buff_Total();
}

HRESULT CBuff_Manager::Equip_Armor(const CPlayer::PLAYER_TYPE eType, const BUFF_INFO* pInfo) {
memcpy(&m_tBuff_Armor[eType], pInfo, sizeof(BUFF_INFO));

	return Calc_Buff_Total();;
}

HRESULT CBuff_Manager::Equip_Accessory(const CPlayer::PLAYER_TYPE eType, const BUFF_INFO* pInfo) {
memcpy(&m_tBuff_Accessory, pInfo, sizeof(BUFF_INFO));

	return Calc_Buff_Total();;
}

const _uint& CBuff_Manager::Get_Buff_MaxHp(const CPlayer::PLAYER_TYPE& eType) {
return m_tBuff_Total[eType].iMaxHp;
}

const _uint& CBuff_Manager::Get_Buff_Damage(const CPlayer::PLAYER_TYPE& eType) {
return m_tBuff_Total[eType].iDamage;
}

const _uint& CBuff_Manager::Get_Buff_Defense(const CPlayer::PLAYER_TYPE& eType) {
return m_tBuff_Total[eType].iDefense;
}

const _uint& CBuff_Manager::Get_Buff_Penetration(const CPlayer::PLAYER_TYPE& eType) {
return m_tBuff_Total[eType].iPenetration;
}

const BUFF_INFO& CBuff_Manager::Get_Buff_Info(const CPlayer::PLAYER_TYPE& eType) {
return m_tBuff_Total[eType];
}

const BUFF_INFO& CBuff_Manager::Get_Info_Weapon(const CPlayer::PLAYER_TYPE& eType) {
return m_tBuff_Weapon[eType];
}

const BUFF_INFO& CBuff_Manager::Get_Info_Armor(const CPlayer::PLAYER_TYPE& eType) {
return m_tBuff_Armor[eType];
}

const BUFF_INFO& CBuff_Manager::Get_Info_Accessory(const CPlayer::PLAYER_TYPE& eType) {
return m_tBuff_Accessory[eType];
}

const _float CBuff_Manager::Get_Remaining_Food_Buff_Duration_Percent() {
if (m_tBuff_Food.fDuration == 0) { return 0.f; }

	return m_tBuff_Food.fTimeAcc / m_tBuff_Food.fDuration;
}

const _float CBuff_Manager::Get_Remaining_Personal_Buff_Duration_Percent(const CPlayer::PLAYER_TYPE& eType) {
if (m_tBuff_Personal[eType].fDuration == 0) { return 0.f; }

	return m_tBuff_Personal[eType].fTimeAcc / m_tBuff_Personal[eType].fDuration;
}

const _float CBuff_Manager::Get_Remaining_Team_Buff_Duration_Percent() {
if (m_tBuff_Team.fDuration == 0) { return 0.f; }

	return m_tBuff_Team.fTimeAcc / m_tBuff_Team.fDuration;
}

void CBuff_Manager::Clear_Battle_Buff_Target(const CPlayer::PLAYER_TYPE& eType) {
if (m_tBuff_Personal[eType].iMaxHp > 0) { PLAYERMANAGER->Add_MaxHP(eType, -(_int)m_tBuff_Personal[eType].iMaxHp); }
memset(&m_tBuff_Personal[eType], 0, sizeof(BUFF_INFO));
}

void CBuff_Manager::Clear_Battle_Buff_All() {
for (_uint i = 0; i < CPlayer::PLAYER_END; ++i) {
Clear_Battle_Buff_Target((CPlayer::PLAYER_TYPE)i);
if (m_tBuff_Team.iMaxHp > 0) { PLAYERMANAGER->Add_MaxHP((CPlayer::PLAYER_TYPE)i, -(_int)m_tBuff_Team.iMaxHp); }
}

	memset(&m_tBuff_Team, 0, sizeof(BUFF_INFO));
}

HRESULT CBuff_Manager::Update(const _float& fTimeDelta) {
const _float fCalcTimeDelta = fTimeDelta * m_pGameInstance->Get_GlobalTimeScale();

	if (m_tBuff_Food.fTimeAcc > 0.f) { m_tBuff_Food.fTimeAcc -= fCalcTimeDelta; if (m_tBuff_Food.fTimeAcc < 0.f) { Calc_Buff_Total(); } }
	if (m_tBuff_Team.fTimeAcc > 0.f) { m_tBuff_Team.fTimeAcc -= fCalcTimeDelta; if (m_tBuff_Team.fTimeAcc < 0.f) { Calc_Buff_Total(); } }
	for (_uint i = 0; i < CPlayer::PLAYER_END; ++i) { if (m_tBuff_Personal[i].fTimeAcc > 0.f) { m_tBuff_Personal[i].fTimeAcc -= fCalcTimeDelta; if (m_tBuff_Personal[i].fTimeAcc < 0.f) { ZeroMemory(&m_tBuff_Personal[i], sizeof(BUFF_INFO)); Calc_Buff_Total(); } } }

	return S_OK;
}

HRESULT CBuff_Manager::Initialize_Buff_Manager() {
m_pGameInstance = CGameInstance::GetInstance();
Safe_AddRef(m_pGameInstance);

	return S_OK;
}

void CBuff_Manager::Free() {
Safe_Release(m_pGameInstance);
}

HRESULT CBuff_Manager::Calc_Buff_Total() {
for (_uint i = 0; i < CPlayer::PLAYER_END; ++i) {
if (m_tBuff_Total[i].iMaxHp > 0) { PLAYERMANAGER->Add_MaxHP((CPlayer::PLAYER_TYPE)i, -(_int)m_tBuff_Total[i].iMaxHp); }

		if (m_tBuff_Food.fTimeAcc <= 0.f) { ZeroMemory(&m_tBuff_Food, sizeof(BUFF_INFO)); }
		if (m_tBuff_Team.fTimeAcc <= 0.f) { ZeroMemory(&m_tBuff_Team, sizeof(BUFF_INFO)); }

		m_tBuff_Total[i].iMaxHp = m_tBuff_Food.iMaxHp + m_tBuff_Team.iMaxHp + m_tBuff_Personal[i].iMaxHp + m_tBuff_Weapon[i].iMaxHp + m_tBuff_Armor[i].iMaxHp + m_tBuff_Accessory[i].iMaxHp;
		m_tBuff_Total[i].iDamage = m_tBuff_Food.iDamage + m_tBuff_Team.iDamage + m_tBuff_Personal[i].iDamage + m_tBuff_Weapon[i].iDamage + m_tBuff_Armor[i].iDamage + m_tBuff_Accessory[i].iDamage;
		m_tBuff_Total[i].iDefense = m_tBuff_Food.iDefense + m_tBuff_Team.iDefense + m_tBuff_Personal[i].iDefense + m_tBuff_Weapon[i].iDefense + m_tBuff_Armor[i].iDefense + m_tBuff_Accessory[i].iDefense;
		m_tBuff_Total[i].iPenetration = m_tBuff_Food.iPenetration + m_tBuff_Team.iPenetration + m_tBuff_Personal[i].iPenetration + m_tBuff_Weapon[i].iPenetration + m_tBuff_Armor[i].iPenetration + m_tBuff_Accessory[i].iPenetration;

		if (m_tBuff_Total[i].iMaxHp > 0) { PLAYERMANAGER->Add_MaxHP((CPlayer::PLAYER_TYPE)i, m_tBuff_Total[i].iMaxHp); }
	}

	return S_OK;
}
```

</details>

## 사운드 매니저

FMOD 기반 사운드 매니저입니다.
Master 아래에 BGM·Voice·SFX 그룹을 두고, SFX 아래에 다시 UI·게임·캐릭터별(SFX_ALPEN, SFX_SHIONNE 등) 하위 그룹을 둔 계층형 채널 그룹으로 구성해, 그룹 단위로 볼륨·음소거·일시정지를 제어할 수 있게 했습니다.

<details class="code-block">
<summary>Sound_Manager.h <span class="file-badge">사운드 매니저 클래스 구조</span></summary>

```cpp
#include "Base.h"
#include "Engine_Defines.h"
#include <codecvt>

BEGIN(Engine)

class CSound_Manager final : public CBase {
public:
enum SOUNDGROUP {
MASTER,
BGM,
VOICE,
SFX,
SFX_UI,
SFX_GAME,
SFX_GAME_SUB,
SFX_ALPEN,
SFX_SHIONNE,
SFX_LINWELL,
SFX_LAW,
MAX_GROUPS
};
struct Group {
ChannelGroup* pGroup = {nullptr};
_bool isMuted = {false};
_bool isPaused = {false};
float fVolume = {1.f};
};

    struct SoundChannelInfo {
        Channel* pChannel = { nullptr };
        _tchar szSoundKey[MAX_PATH] = { L"" };
        _float fDuration = { 0.f };
        _float fTimeAcc = { 0.f };
    };

private:
CSound_Manager() = default;
virtual ~CSound_Manager() = default;

public:
void Update_Sound_Manager(const _float& fTimeDelta);

public:
HRESULT CheckDuplication_PlaySound(CHANNELID eID, const _tchar* pSoundKey, const _float& fVolume, const _float3* pPos = nullptr);
_bool isPlay(CHANNELID eID, const _tchar* pSoundKey);
_bool isPlayAnySound();
_uint Get_Position(CHANNELID eID, const _tchar* pSoundKey);
HRESULT Play(CHANNELID eID, const _tchar* pSoundKey, const _float& fVolume, const _float3* pPos = nullptr, const _uint& iPosition = 0, const _float& fMaxDist = SOUND_MAX_DISTANCE);
HRESULT PlayWithDuration(CHANNELID eID, const _tchar* pSoundKey, const _float& fVolume, const _float& fDuration = 1.f, const _bool& bLoop = false, const _float3* pPos = nullptr, const _float& fMaxDist = SOUND_MAX_DISTANCE);
HRESULT Stop(CHANNELID eID);
HRESULT Stop(CHANNELID eID, const _tchar* pSoundKey);
HRESULT StopLoop(CHANNELID eID);
HRESULT StopAll();

public:
HRESULT Set_Volume(CHANNELID eID, const _float& fVolume);
HRESULT Load_SoundFile(const _tchar* pSoundKey, const _tchar* pSoundFile, const _bool& is3D = false);
HRESULT Load_SoundFolder(const _tchar* pSoundFolder, const _tchar* pExtension, const _bool& is3D = false);
HRESULT Set_Listener(const _float3& vPos, const _float3& vLook, const _float3& vUp, const _float3& vVelocity = _float3(0.f, 0.f, 0.f));

public:
HRESULT Pause_Group(const SOUNDGROUP& eGroup);
HRESULT Resume_Group(const SOUNDGROUP& eGroup);
HRESULT Mute_Group(const SOUNDGROUP& eGroup, const _bool& isMuted);
HRESULT Set_Group_Volume(const SOUNDGROUP& eGroup, const _float& fVolume);
HRESULT Set_Pitch(const SOUNDGROUP& eGroup, const _float& fPitch);

public:
static CSound_Manager* Create();
virtual void Free() override;

private:
HRESULT Initialize_Sound_Manager();

private:
Sound* Find_Sound(const _tchar* pSoundKey);
void Find_SoundGroup(const CHANNELID& eID, _Out_ _uint& iIndex);

private:
map<const _wstring, Sound*> m_Sounds;
Channel* m_pChannels[MAX_CHANNEL] = {nullptr};
System* m_pSystem = {nullptr};

    Group m_SoundGroups[MAX_GROUPS] = {};

    _float3 m_ChannelPos[MAX_CHANNEL] = {_float3(0.f, 0.f, 0.f)};

    wstring_convert<codecvt_utf8_utf16<_tchar>> m_Converter;

    vector<SoundChannelInfo> m_PlayingSounds;
};

END
```

</details>

`Initialize_Sound_Manager`는 채널 그룹을 생성하고 `addGroup`으로 계층을 연결합니다.
`Load_SoundFolder`는 폴더를 재귀적으로 순회하며 확장자가 맞는 파일을 로드하고, 2D/3D 여부에 따라 태그에 접미사(`_2D` / `_3D`)를 붙여 사운드 키로 등록합니다.
`Play`는 사운드를 재생할 때 위치 정보가 있으면 3D 감쇠(min/max distance)를 설정하고, BGM은 루프 모드로 재생합니다.
`PlayWithDuration`은 지정한 시간이 지나면 자동으로 멈추도록 재생 중인 채널을 `m_PlayingSounds`에 기록하고, `Update_Sound_Manager`가 매 프레임 누적 시간을 확인해 만료된 채널을 정지·제거합니다.
`CheckDuplication_PlaySound`는 같은 사운드가 이미 재생 중이면 다시 재생하지 않도록 그룹 내 채널을 검사합니다.

<details class="code-block">
<summary>Sound_Manager.cpp <span class="file-badge">FMOD 사운드 매니저 구현</span></summary>

```cpp
#include "Sound_Manager.h"
#include <iostream>

void CSound_Manager::Update_Sound_Manager(const _float& fTimeDelta) {
for (auto iter = m_PlayingSounds.begin(); iter != m_PlayingSounds.end(); ) {
(*iter).fTimeAcc += fTimeDelta;

        if ((*iter).fTimeAcc >= (*iter).fDuration) {
            _bool isPlaying = { false };
            (*iter).pChannel->isPlaying(&isPlaying);
            if (isPlaying) { (*iter).pChannel->stop(); }
            iter = m_PlayingSounds.erase(iter);
        }
        else { ++iter; }
    }

    m_pSystem->update();
}

HRESULT CSound_Manager::CheckDuplication_PlaySound(CHANNELID eID, const _tchar* pSoundKey, const _float& fVolume, const _float3* pPos) {
m_pSystem->update();

    Sound* pSound = Find_Sound(pSoundKey);
    NULL_CHECK_RETURN(pSound, E_FAIL);

    _uint iIndex = {0};
    Find_SoundGroup(eID, iIndex);

    _int iNumChannels{};
    m_SoundGroups[iIndex].pGroup->getNumChannels(&iNumChannels);

    for (int i = 0; i < iNumChannels; ++i) {
        Channel* pChannel = nullptr;
        m_SoundGroups[iIndex].pGroup->getChannel(i, &pChannel);

        Sound* currentSound = nullptr;
        pChannel->getCurrentSound(&currentSound);

        if (currentSound == pSound) {
            return S_OK;
        }
    }

    Play(eID, pSoundKey, fVolume, pPos);

    return S_OK;
}

_bool CSound_Manager::isPlay(CHANNELID eID, const _tchar* pSoundKey) {
m_pSystem->update();

    Sound* pSound = Find_Sound(pSoundKey);
    if (pSound == nullptr)
        return false;

    _uint iIndex = {0};
    Find_SoundGroup(eID, iIndex);

    _int iNumChannels{};
    m_SoundGroups[iIndex].pGroup->getNumChannels(&iNumChannels);

    for (int i = 0; i < iNumChannels; ++i) {
        Channel* pChannel = nullptr;
        m_SoundGroups[iIndex].pGroup->getChannel(i, &pChannel);

        Sound* currentSound = nullptr;
        pChannel->getCurrentSound(&currentSound);

        if (currentSound == pSound) {
            return true;
        }
    }

    return false;
}

_bool CSound_Manager::isPlayAnySound() {
m_pSystem->update();

    for (_uint i = 0; i < MAX_CHANNEL; ++i) {
        _uint iIndex = {0};
        Find_SoundGroup((CHANNELID)i, iIndex);

        _int iNumChannels{};
        m_SoundGroups[iIndex].pGroup->getNumChannels(&iNumChannels);

        if (iNumChannels)
            return true;
    }

    return false;
}

_uint CSound_Manager::Get_Position(CHANNELID eID, const _tchar* pSoundKey) {
m_pSystem->update();

    Sound* pSound = Find_Sound(pSoundKey);
    if (!pSound)
        return 0;

    _uint iIndex = {0};
    Find_SoundGroup(eID, iIndex);

    _int iNumChannels{};
    m_SoundGroups[iIndex].pGroup->getNumChannels(&iNumChannels);

    for (int i = 0; i < iNumChannels; ++i) {
        Channel* pChannel = nullptr;
        m_SoundGroups[iIndex].pGroup->getChannel(i, &pChannel);

        Sound* currentSound = nullptr;
        pChannel->getCurrentSound(&currentSound);

        if (currentSound == pSound) {
            _uint position = 0;
            pChannel->getPosition(&position, FMOD_TIMEUNIT_MS);
            return position;
        }
    }

    return 0;   
}

HRESULT CSound_Manager::Play(CHANNELID eID, const _tchar* pSoundKey, const _float& fVolume, const _float3* pPos, const _uint& iPosition, const _float& fMaxDist) {
Sound* pSound = Find_Sound(pSoundKey);
NULL_CHECK_RETURN(pSound, E_FAIL);

    // 사운드 재생 (Paused 상태로 시작하여 속성 세팅 후 재생)
    m_pSystem->playSound(pSound, nullptr, false, &m_pChannels[eID]);
    if (iPosition) {
        m_pChannels[eID]->setPosition(iPosition, FMOD_TIMEUNIT_MS);
    }

    // 3D 사운드 처리 (위치 정보가 있을 경우)
    if (pPos) {
        m_ChannelPos[eID] = *pPos;
        // 3D 위치 및 속도 설정
        m_pChannels[eID]->set3DAttributes(reinterpret_cast<const FMOD_VECTOR*>(&m_ChannelPos[eID]), nullptr);

        float fMinDist = 3.f;

        // 거리 감쇠 설정
        m_pChannels[eID]->set3DMinMaxDistance(fMinDist, fMaxDist);
        m_pChannels[eID]->set3DConeSettings(360.f, 360.f, 1.0f); // 모든 방향에서 소리 발생, 외부에서도 감쇠 없이 소리 유지
    }
    if (eID == SOUND_BGM) {
        m_pChannels[eID]->setMode(FMOD_LOOP_NORMAL);
    }
    else {
        m_pChannels[eID]->setChannelGroup(m_SoundGroups[SFX].pGroup);
    }

    // 채널 그룹 할당 및 볼륨 설정
    _uint iIndex = {0};

    Find_SoundGroup(eID, iIndex);

    m_pChannels[eID]->setVolume(fVolume);
    m_pChannels[eID]->setChannelGroup(m_SoundGroups[iIndex].pGroup);
    m_pSystem->update();

    return S_OK;
}

HRESULT CSound_Manager::PlayWithDuration(CHANNELID eID, const _tchar* pSoundKey, const _float& fVolume, const _float& fDuration, const _bool& bLoop, const _float3* pPos, const _float& fMaxDist) {
FAILED_CHECK_RETURN(Play(eID, pSoundKey, fVolume, pPos, 0, fMaxDist), E_FAIL);

    if (bLoop) { m_pChannels[eID]->setMode(FMOD_LOOP_NORMAL); }
    else { m_pChannels[eID]->setMode(FMOD_LOOP_OFF); }

    if (fDuration > 0.f) {
        SoundChannelInfo SoundInfo = { };
        SoundInfo.pChannel = m_pChannels[eID];
        wcsncpy_s(SoundInfo.szSoundKey, pSoundKey, MAX_PATH);
        SoundInfo.fDuration = fDuration;

        m_PlayingSounds.push_back(SoundInfo);
    }

    return S_OK;
}

HRESULT CSound_Manager::Stop(CHANNELID eID) {
m_pChannels[eID]->stop();

    return S_OK;
}

HRESULT CSound_Manager::Stop(CHANNELID eID, const _tchar* pSoundKey) {
Sound* pSound = Find_Sound(pSoundKey);
if (!pSound) { return E_FAIL; }

    _uint iIndex = { 0 };
    Find_SoundGroup(eID, iIndex);

    _int iNumChannels = { 0 };
    m_SoundGroups[iIndex].pGroup->getNumChannels(&iNumChannels);

    for (_uint i = 0; i < iNumChannels; ++i) {
        Channel* pChannel = { nullptr };
        m_SoundGroups[iIndex].pGroup->getChannel(i, &pChannel);

        Sound* pCurrentSound = { nullptr };
        pChannel->getCurrentSound(&pCurrentSound);

        if (pCurrentSound == pSound) {
            pChannel->stop();
            return S_OK;
        }
    }

    return E_FAIL;
}

HRESULT CSound_Manager::StopLoop(CHANNELID eID) {
NULL_CHECK_RETURN(m_SoundGroups[eID].pGroup, E_FAIL);

    int iNumChannels = 0;
    m_SoundGroups[eID].pGroup->getNumChannels(&iNumChannels);

    for (int i = 0; i < iNumChannels; ++i) {
        Channel* pChannel = { nullptr };
        m_SoundGroups[eID].pGroup->getChannel(i, &pChannel);

        if (!pChannel) { continue; }

        FMOD_MODE mode = { };
        pChannel->getMode(&mode);

        if (mode & FMOD_LOOP_NORMAL) {
            pChannel->stop();

            for (auto iter = m_PlayingSounds.begin(); iter != m_PlayingSounds.end(); ) {
                if (iter->pChannel == pChannel) { iter = m_PlayingSounds.erase(iter); }
                else { ++iter; }
            }
        }
    }

    return S_OK;
}

HRESULT CSound_Manager::StopAll() {
for (_uint i = 0; i < MAX_CHANNEL; ++i) {
m_pChannels[i]->stop();
}

    return S_OK;
}

HRESULT CSound_Manager::Set_Volume(CHANNELID eID, const _float& fVolume) {
m_pChannels[eID]->setVolume(fVolume);
m_pSystem->update();

    return S_OK;
}

HRESULT CSound_Manager::Load_SoundFile(const _tchar* pSoundKey, const _tchar* pSoundFile, const _bool& is3D) {
Sound* pSound = {nullptr};
FMOD_MODE iMode = is3D ? (FMOD_3D | FMOD_3D_LINEARROLLOFF) : FMOD_DEFAULT;

    FMOD_RESULT eRes = m_pSystem->createSound(m_Converter.to_bytes(pSoundFile).c_str(), iMode, nullptr, &pSound);
    if (eRes == FMOD_OK) {
        m_Sounds.emplace(pSoundKey, pSound);
    }
    else {
        wcout << pSoundKey << endl;
        return E_FAIL;
    }

    m_pSystem->update();

    return S_OK;
}

HRESULT CSound_Manager::Load_SoundFolder(const _tchar* pSoundFolder, const _tchar* pExtension, const _bool& is3D) {
WIN32_FIND_DATA FindFileData = {};
HANDLE hFind = FindFirstFile((_wstring(pSoundFolder) + L"/*").c_str(), &FindFileData);

    if (hFind == INVALID_HANDLE_VALUE) {
        MSG_BOX("Failed to Open Directory");
        return E_FAIL;
    }

    do {
        _wstring strFileName = FindFileData.cFileName;

        if (strFileName == L"." || strFileName == L"..") {
            continue;
        }

        _wstring strFullPath = pSoundFolder;
        if (strFullPath.back() != L''/'') {
            strFullPath += L''/'';
        }
        strFullPath += strFileName;

        if (FindFileData.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) {
            Load_SoundFolder(strFullPath.c_str(), pExtension, is3D);
        }
        else {
            _tchar szExtension[_MAX_EXT] = L"";
            _tchar szTag[MAX_PATH] = L"";
            _wsplitpath_s(strFileName.c_str(), nullptr, 0, nullptr, 0, szTag, MAX_PATH, szExtension, _MAX_EXT);

            if (!is3D) {
                lstrcat(szTag, L"_2D");
            }
            else {
                lstrcat(szTag, L"_3D");
            }

            if (_wcsicmp(szExtension, pExtension) == 0) {
                Load_SoundFile(szTag, strFullPath.c_str(), is3D);
            }
        }

    } while (FindNextFile(hFind, &FindFileData) != 0);

    FindClose(hFind);

    return S_OK;
}

HRESULT CSound_Manager::Set_Listener(const _float3& vPos, const _float3& vLook, const _float3& vUp, const _float3& vVelocity) {
// 엔진의 Vector3를 FMOD_VECTOR로 캐스팅
FMOD_VECTOR Position = *reinterpret_cast<const FMOD_VECTOR*>(&vPos);
FMOD_VECTOR Forward = *reinterpret_cast<const FMOD_VECTOR*>(&vLook);
FMOD_VECTOR Up = *reinterpret_cast<const FMOD_VECTOR*>(&vUp);
FMOD_VECTOR Velocity = *reinterpret_cast<const FMOD_VECTOR*>(&vVelocity);

    // 3D 리스너 속성 업데이트
    m_pSystem->set3DListenerAttributes(0, &Position, &Velocity, &Forward, &Up);
    m_pSystem->update();

    return S_OK;
}

HRESULT CSound_Manager::Pause_Group(const SOUNDGROUP& eGroup) {
if (m_SoundGroups[eGroup].pGroup) {
m_SoundGroups[eGroup].pGroup->setPaused(true);
}

    return S_OK;
}

HRESULT CSound_Manager::Resume_Group(const SOUNDGROUP& eGroup) {
if (m_SoundGroups[eGroup].pGroup) {
m_SoundGroups[eGroup].pGroup->setPaused(false);
}

    return S_OK;
}

HRESULT CSound_Manager::Mute_Group(const SOUNDGROUP& eGroup, const _bool& isMuted) {
m_SoundGroups[eGroup].isMuted = isMuted;
if (m_SoundGroups[eGroup].pGroup) {
m_SoundGroups[eGroup].pGroup->setMute(isMuted);
}

    return S_OK;
}

HRESULT CSound_Manager::Set_Group_Volume(const SOUNDGROUP& eGroup, const _float& fVolume) {
m_SoundGroups[eGroup].fVolume = fVolume;
if (m_SoundGroups[eGroup].pGroup) {
m_SoundGroups[eGroup].pGroup->setVolume(fVolume);
}

    return S_OK;
}

HRESULT CSound_Manager::Set_Pitch(const SOUNDGROUP& eGroup, const _float& fPitch) {
if (m_SoundGroups[eGroup].pGroup) { m_SoundGroups[eGroup].pGroup->setPitch(fPitch); }

    return S_OK;
}

CSound_Manager* CSound_Manager::Create() {
CSound_Manager* pInstance = new CSound_Manager();

    if (FAILED(pInstance->Initialize_Sound_Manager())) {
        MSG_BOX("Failed to Create : CSound_Manager");
        Safe_Release(pInstance);
    }

    return pInstance;
}

void CSound_Manager::Free() {
m_PlayingSounds.clear();

    for (auto& MyPair : m_Sounds) {
        if (MyPair.second) {
            MyPair.second->release();
            MyPair.second = nullptr;
        }
    }
    m_Sounds.clear();

    m_pSystem->release();
}

HRESULT CSound_Manager::Initialize_Sound_Manager() {
System_Create(&m_pSystem, FMOD_VERSION);
m_pSystem->init(512, FMOD_INIT_NORMAL, NULL);

    // 그룹 생성 (Master, BGM, SFX, Voice 등)
    m_pSystem->createChannelGroup("Master", &m_SoundGroups[MASTER].pGroup);

    m_pSystem->createChannelGroup("BGM", &m_SoundGroups[BGM].pGroup);
    m_pSystem->createChannelGroup("Voice", &m_SoundGroups[VOICE].pGroup);
    m_pSystem->createChannelGroup("SFX", &m_SoundGroups[SFX].pGroup);

    // 효과음 하위 그룹 생성
    m_pSystem->createChannelGroup("UI", &m_SoundGroups[SFX_UI].pGroup);
    m_pSystem->createChannelGroup("GAME", &m_SoundGroups[SFX_GAME].pGroup);
    m_pSystem->createChannelGroup("SUBGAME", &m_SoundGroups[SFX_GAME_SUB].pGroup);

    // 캐릭터별 하위 그룹 생성
    m_pSystem->createChannelGroup("SFX_ALPEN", &m_SoundGroups[SFX_ALPEN].pGroup);
    m_pSystem->createChannelGroup("SFX_SHIONNE", &m_SoundGroups[SFX_SHIONNE].pGroup);
    m_pSystem->createChannelGroup("SFX_LINWELL", &m_SoundGroups[SFX_LINWELL].pGroup);
    m_pSystem->createChannelGroup("SFX_LAW", &m_SoundGroups[SFX_LAW].pGroup);

    // 계층 연결
    m_SoundGroups[SFX_GAME].pGroup->addGroup(m_SoundGroups[SFX_ALPEN].pGroup);
    m_SoundGroups[SFX_GAME].pGroup->addGroup(m_SoundGroups[SFX_SHIONNE].pGroup);
    m_SoundGroups[SFX_GAME].pGroup->addGroup(m_SoundGroups[SFX_LINWELL].pGroup);
    m_SoundGroups[SFX_GAME].pGroup->addGroup(m_SoundGroups[SFX_LAW].pGroup);

    m_SoundGroups[SFX].pGroup->addGroup(m_SoundGroups[SFX_UI].pGroup);
    m_SoundGroups[SFX].pGroup->addGroup(m_SoundGroups[SFX_GAME].pGroup);
    m_SoundGroups[SFX].pGroup->addGroup(m_SoundGroups[SFX_GAME_SUB].pGroup);

    m_SoundGroups[MASTER].pGroup->addGroup(m_SoundGroups[BGM].pGroup);
    m_SoundGroups[MASTER].pGroup->addGroup(m_SoundGroups[VOICE].pGroup);
    m_SoundGroups[MASTER].pGroup->addGroup(m_SoundGroups[SFX].pGroup);

    return S_OK;
}

Sound* CSound_Manager::Find_Sound(const _tchar* pSoundKey) {
auto iter = m_Sounds.find(pSoundKey);

    if (iter == m_Sounds.end()) {
        return nullptr;
    }

    return iter->second;
}

void CSound_Manager::Find_SoundGroup(const CHANNELID& eID, _uint& iIndex) {
switch (eID) {
case SOUND_BGM:
iIndex = BGM;
break;

        case SOUND_VOICE:
            iIndex = VOICE;
            break;

        case SOUND_UI:
            iIndex = SFX_UI;
            break;

        case SOUND_GAME:
            iIndex = SFX_GAME;
            break;

        case SOUND_ALPEN:
            iIndex = SFX_ALPEN;
            break;

        case SOUND_SHIONNE:
            iIndex = SFX_SHIONNE;
            break;

        case SOUND_LINWELL:
            iIndex = SFX_LINWELL;
            break;

        case SOUND_LAW:
            iIndex = SFX_LAW;
            break;

        case SOUND_SUBGAME:
            iIndex = SFX_GAME_SUB;
            break;
    }
}
```

</details>
', '{"title":"Tales of Arise 모작 (DirectX11)","menu":"Tales of Arise 모작","subtitle":"DirectX11 프레임워크 기반 액션 RPG 팀 프로젝트","thumbnail":"/media/thumbnails/tales_of_arise.webp","role":"UI, 사운드 매니저","youtube_id":"jXNTBYpz7aw","period":"2024.12.06 ~ 2025.02.21 (약 2개월 반)","members":"6인 (한규만[팀장], 홍우석, 김은수, 황권선, 이성호, 김환영)","github":"https://github.com/Pyke-Lee/FinalTeamProject","tech":["C++","DirectX11","FMOD","HLSL"]}', '', 1, 20);
UPDATE pages SET html = '<h2 id="프로젝트-개요">프로젝트 개요</h2>
<p>3D 액션 RPG Tales of Arise를 DirectX11로 모작한 팀 프로젝트입니다.
6인이 함께 진행했으며, 자체 제작한 DirectX11 프레임워크(GameObject–Component 구조, 프로토타입 클론 방식) 위에 게임을 구현했습니다.
저는 이 프로젝트에서 <strong>UI 전반과 사운드 매니저</strong>를 담당했습니다.</p>
<p>전투 HUD와 인게임 메뉴, 요리·상점·여관 등의 상호작용 UI, 별 잡기(StarCatch) 미니게임을 만들었고, 음식·장비 버프를 통합 관리하는 버프 매니저와 FMOD 기반 사운드 매니저도 구현했습니다.</p>
<h2 id="ui-아키텍처">UI 아키텍처</h2>
<p>UI는 크게 두 갈래로 나뉩니다. 화면 단위 UI 오브젝트는 엔진의 <code>CUI</code>(→ <code>CGameObject</code>)를 상속받아 프로토타입 복제 방식으로 생성하고, UI 안의 개별 버튼은 추상 클래스 <code>CButton</code>을 상속받아 만듭니다.
각 UI는 <code>Opening_Routine</code> / <code>Closing_Routine</code>으로 열고 닫으며, <code>Priority_Update</code>에서 입력, <code>Update</code> / <code>Late_Update</code>에서 상태 갱신, <code>Render</code>에서 셰이더 기반 렌더링을 처리합니다.</p>
<h3 id="버튼-베이스-클래스">버튼 베이스 클래스</h3>
<p><code>CButton</code>은 모든 버튼의 공통 동작을 정의하는 추상 클래스입니다.
위치·크기·중심·혼합색을 담은 <code>UI_BUTTON_DESC</code>로 초기화하며, 마우스가 버튼 영역 안에 있는지 판정하는 호버 로직(<code>IsPosInRect</code>)과 선택 시 강조 테두리를 그리는 <code>Render_Hilights</code>를 공통으로 제공합니다.
<code>Select</code> / <code>IsSelected</code> / <code>Interect</code>는 가상 함수로 두어 파생 버튼이 각자 동작을 구현하도록 했습니다.</p>
<details class="code-block">
<summary>Button.h <span class="file-badge">버튼 추상 베이스 클래스</span></summary><pre><code class="language-cpp">#pragma once
#include &quot;Client_Defines.h&quot;
#include &quot;Base.h&quot;
#include &quot;Transform.h&quot;
#include &quot;CustomFont.h&quot;

BEGIN(Engine)
class CGameInstance;
class CVIBuffer_Rect;
class CTexture;
class CShader;
END

BEGIN(Client)

class CButton abstract : public CBase {
public:
struct UI_BUTTON_DESC {
_float2 vPos = { 0.f, 0.f };
_float2 vCenter = { 0.f, 0.f };
_float2 vSize = { 0.f, 0.f };
_float4 vMixColor = { 1.f, 1.f, 1.f, 1.f };
};

protected:
explicit CButton(ID3D11Device* pDevice, ID3D11DeviceContext* pContext);
virtual ~CButton() = default;

public:
_bool							IsHovered();
void							Update_Angle(const _float&amp; fAngle) { m_fAngle = fAngle; }
virtual void					Select() { }
virtual _bool					IsSelected() { return false; }
virtual void					Interect() { }

public:
virtual void					Priority_Update(const _float&amp; fTimeDelta);
virtual void					Update(const _float&amp; fTimeDelta);
virtual void					Late_Update(const _float&amp; fTimeDelta);
virtual HRESULT					Render();

protected:
virtual HRESULT					Initialize(void* pArg);

protected:
virtual void					Free() override;

protected:
_bool							IsPosInRect();
void							Add_Component(const _uint&amp; iLevelIndex, const _wstring&amp; strPrototypeTag, CComponent** ppOut, void* pArg = nullptr);
HRESULT							Render_Hilights(const _bool&amp; bSelect);

protected:
ID3D11Device*					m_pDevice = { nullptr };
ID3D11DeviceContext*			m_pContext = { nullptr };

	Engine::CGameInstance*			m_pGameInstance = { nullptr };
	Engine::CVIBuffer_Rect*			m_pBufferCom = { nullptr };
	Engine::CTransform*				m_pTransformCom = { nullptr };
	Engine::CTexture*				m_pSelectTextureCom[2] = { nullptr };
	Engine::CShader*				m_pShaderCom = { nullptr };

	_float4x4						m_ViewMatrix = { }, m_ProjMatrix = { };

	_float2							m_vCenter = { 0.f, 0.f };
	_float2							m_vSize = { 0.f, 0.f };

	_float4							m_vMixColor = { 1.f, 1.f, 1.f, 1.f };
	_float4							m_vHilightColor = { 1.f, 1.f, 1.f, 1.f };
	_float							m_fAlpha = { 1.f };
	_float							m_fAngle = { 0.f };

	_float2							m_vTextureSize = { 1920.f, 1080.f };
	_float2							m_vRenderSize = { 1920.f, 1080.f };
	_float2							m_vBorderSize = { 1.f, 1.f };
};

END
</code></pre>
</details><p><code>Initialize</code>에서는 Transform·버퍼·셰이더·선택 텍스처 컴포넌트를 붙이고, 윈도우 좌표를 화면 중심 기준(<code>(x - 화면너비/2)</code>, <code>(-y + 화면높이/2)</code>)으로 변환한 뒤 직교 투영 행렬을 설정합니다.
<code>IsPosInRect</code>는 버튼의 사각 경계와 마우스 좌표를 비교해 호버 여부를 반환하고, <code>Render_Hilights</code>는 선택된 버튼에만 프레임 텍스처와 강조색(<code>m_vHilightColor</code>)을 알파 블렌딩으로 덧그립니다.</p>
<details class="code-block">
<summary>Button.cpp <span class="file-badge">버튼 공통 로직 구현</span></summary><pre><code class="language-cpp">#include &quot;stdafx.h&quot;
#include &quot;Button.h&quot;
#include &quot;GameInstance.h&quot;
#include &quot;VIBuffer_Rect.h&quot;

CButton::CButton(ID3D11Device* pDevice, ID3D11DeviceContext* pContext) {
m_pDevice = pDevice;
Safe_AddRef(m_pDevice);

	m_pContext = pContext;
	Safe_AddRef(m_pContext);

	m_pGameInstance = CGameInstance::GetInstance();
	Safe_AddRef(m_pGameInstance);
}

_bool CButton::IsHovered() {
return IsPosInRect();
}

void CButton::Priority_Update(const _float&amp; fTimeDelta) {
}

void CButton::Update(const _float&amp; fTimeDelta) {
}

void CButton::Late_Update(const _float&amp; fTimeDelta) {
}

HRESULT CButton::Render() {
return S_OK;
}

HRESULT CButton::Initialize(void* pArg) {
if (pArg) {
UI_BUTTON_DESC* pDesc = static_cast&lt;UI_BUTTON_DESC*&gt;(pArg);

		m_vCenter = pDesc-&gt;vPos + pDesc-&gt;vCenter;
		m_vSize = pDesc-&gt;vSize;
		m_vMixColor = pDesc-&gt;vMixColor;
	}

	m_pTransformCom = CTransform::Create(m_pDevice, m_pContext);
	NULL_CHECK_RETURN(m_pTransformCom, E_FAIL);

	Add_Component(LEVEL_STATIC, L&quot;Prototype_Component_VIBuffer_Rect&quot;, reinterpret_cast&lt;CComponent**&gt;(&amp;m_pBufferCom));
	Add_Component(LEVEL_STATIC, L&quot;Prototype_Component_Shader_VtxPosTex&quot;, reinterpret_cast&lt;CComponent**&gt;(&amp;m_pShaderCom));
	Add_Component(LEVEL_STATIC, L&quot;Prototype_Component_Texture_UI_Menu_Select&quot;, reinterpret_cast&lt;CComponent**&gt;(&amp;m_pSelectTextureCom[0]));
	Add_Component(LEVEL_STATIC, L&quot;Prototype_Component_Texture_UI_Frame&quot;, reinterpret_cast&lt;CComponent**&gt;(&amp;m_pSelectTextureCom[1]));

	m_pTransformCom-&gt;Set_Pos(_float4((m_vCenter.x - (g_iWinSizeX &gt;&gt; 1)), (-m_vCenter.y + (g_iWinSizeY &gt;&gt; 1)), 0.f, 1.f));
	m_pTransformCom-&gt;Set_Scaling(m_vSize.x, m_vSize.y, 1.f);

	_uint iNumViewports = { 1 };
	D3D11_VIEWPORT ViewportDesc = { };
	ZeroMemory(&amp;ViewportDesc, sizeof(D3D11_VIEWPORT));
	m_pContext-&gt;RSGetViewports(&amp;iNumViewports, &amp;ViewportDesc);

	m_ViewMatrix = XMMatrixIdentity();
	m_ProjMatrix = XMMatrixOrthographicLH(ViewportDesc.Width, ViewportDesc.Height, 0.f, 1.f);

	m_vHilightColor = { (236.f / 255.f), (208.f / 255.f), (91.f / 255.f), 1.f };

	m_vTextureSize = { 128.f, 32.f };
	m_vRenderSize = m_vSize;
	m_vBorderSize = { 1.f, 1.f };

	return S_OK;
}

void CButton::Free() {
Safe_Release(m_pBufferCom);
Safe_Release(m_pTransformCom);
for (_uint i = 0; i &lt; 2; ++i) { Safe_Release(m_pSelectTextureCom[i]); }
Safe_Release(m_pShaderCom);

	Safe_Release(m_pGameInstance);
	Safe_Release(m_pContext);
	Safe_Release(m_pDevice);
}

_bool CButton::IsPosInRect() {
_float fLeft = { 0.f }, fRight = { 0.f }, fTop = { 0.f }, fBottom = { 0.f };

	fLeft = m_vCenter.x - (m_vSize.x * 0.5f);
	fRight = m_vCenter.x + (m_vSize.x * 0.5f);
	fTop = m_vCenter.y - (m_vSize.y * 0.5f);
	fBottom = m_vCenter.y + (m_vSize.y * 0.5f);

	_float2 vMousePos = m_pGameInstance-&gt;Get_MousePos();

	if (fLeft &lt; vMousePos.x &amp;&amp; vMousePos.x &lt; fRight &amp;&amp; fTop &lt; vMousePos.y &amp;&amp; vMousePos.y &lt; fBottom) { return true; }

	return false;
}

void CButton::Add_Component(const _uint&amp; iLevelIndex, const _wstring&amp; strPrototypeTag, CComponent** ppOut, void* pArg) {
CComponent* pComponent = m_pGameInstance-&gt;Clone_Component(iLevelIndex, strPrototypeTag, pArg);
NULL_CHECK(pComponent);

	*ppOut = pComponent;
}

HRESULT CButton::Render_Hilights(const _bool&amp; bSelect) {
if (!bSelect) { return S_OK; }

	FAILED_CHECK_RETURN(m_pTransformCom-&gt;Bind_ShaderResource(m_pShaderCom, &quot;g_WorldMatrix&quot;), E_FAIL);
	FAILED_CHECK_RETURN(m_pShaderCom-&gt;Bind_Matrix(&quot;g_ViewMatrix&quot;, &amp;m_ViewMatrix), E_FAIL);
	FAILED_CHECK_RETURN(m_pShaderCom-&gt;Bind_Matrix(&quot;g_ProjMatrix&quot;, &amp;m_ProjMatrix), E_FAIL);

	if (abs(m_vSize.x - m_vSize.y) &gt;= 2.f * min(abs(m_vSize.x), abs(m_vSize.y))) { FAILED_CHECK_RETURN(m_pSelectTextureCom[1]-&gt;Bind_ShaderResource(m_pShaderCom, &quot;g_DiffuseTexture&quot;, 4), E_FAIL); }
	else { FAILED_CHECK_RETURN(m_pSelectTextureCom[1]-&gt;Bind_ShaderResource(m_pShaderCom, &quot;g_DiffuseTexture&quot;, 3), E_FAIL); }

	FAILED_CHECK_RETURN(m_pShaderCom-&gt;Bind_RawValue(&quot;g_vFirstColor&quot;, &amp;Colors::White, sizeof(_float4)), E_FAIL);

	m_fAlpha = 0.25f;
	FAILED_CHECK_RETURN(m_pShaderCom-&gt;Bind_RawValue(&quot;g_fAlpha&quot;, &amp;m_fAlpha, sizeof(_float)), E_FAIL);

	FAILED_CHECK_RETURN(m_pShaderCom-&gt;Bind_RawValue(&quot;g_vTextureFullSize&quot;, &amp;m_vTextureSize, sizeof(_float2)), E_FAIL);
	FAILED_CHECK_RETURN(m_pShaderCom-&gt;Bind_RawValue(&quot;g_vTexturePieceSize&quot;, &amp;m_vRenderSize, sizeof(_float2)), E_FAIL);
	FAILED_CHECK_RETURN(m_pShaderCom-&gt;Bind_RawValue(&quot;g_vTextureIndex&quot;, &amp;m_vBorderSize, sizeof(_float2)), E_FAIL);

	FAILED_CHECK_RETURN(m_pShaderCom-&gt;Begin(12), E_FAIL);
	FAILED_CHECK_RETURN(m_pBufferCom-&gt;Bind_Buffers(), E_FAIL);
	FAILED_CHECK_RETURN(m_pBufferCom-&gt;Render(), E_FAIL);

	FAILED_CHECK_RETURN(m_pSelectTextureCom[0]-&gt;Bind_ShaderResource(m_pShaderCom, &quot;g_DiffuseTexture&quot;, 0), E_FAIL);

	FAILED_CHECK_RETURN(m_pShaderCom-&gt;Bind_RawValue(&quot;g_vFirstColor&quot;, &amp;m_vHilightColor, sizeof(_float4)), E_FAIL);

	m_fAlpha = 1.f;
	FAILED_CHECK_RETURN(m_pShaderCom-&gt;Bind_RawValue(&quot;g_fAlpha&quot;, &amp;m_fAlpha, sizeof(_float)), E_FAIL);
	FAILED_CHECK_RETURN(m_pShaderCom-&gt;Bind_RawValue(&quot;g_fAngle&quot;, &amp;m_fAngle, sizeof(_float)), E_FAIL);

	_float2 vSize = m_pSelectTextureCom[0]-&gt;Get_TextureSize(0);
	_float fAspect = vSize.x / vSize.y;

	FAILED_CHECK_RETURN(m_pShaderCom-&gt;Bind_RawValue(&quot;g_fAspect&quot;, &amp;fAspect, sizeof(_float)), E_FAIL);

	FAILED_CHECK_RETURN(m_pShaderCom-&gt;Begin(9), E_FAIL);
	FAILED_CHECK_RETURN(m_pBufferCom-&gt;Bind_Buffers(), E_FAIL);
	FAILED_CHECK_RETURN(m_pBufferCom-&gt;Render(), E_FAIL);

	return S_OK;
}
</code></pre>
</details><h2 id="전투-hud">전투 HUD</h2>
<p>전투 UI는 현재 조작 중인 플레이어의 체력 게이지와 타깃으로 지정된 몬스터의 머리 위 체력 바를 그립니다.
핵심은 3D 월드에 있는 캐릭터의 위치를 스크린 좌표로 투영해 2D UI를 정확한 자리에 올리는 것입니다.</p>
<p><code>ControlledPlayerInfo</code>는 플레이어의 월드 행렬에 뷰·투영 행렬을 곱해 클립 공간 좌표를 구하고, w로 나눠 NDC로 바꾼 뒤 뷰포트 크기로 스크린 좌표를 계산합니다.
<code>TargetMonsterInfo</code>는 먼저 타깃의 콜라이더 타입(AABB/OBB/Sphere)에 맞게 절두체 컬링을 해 화면 밖 대상을 걸러내고, 바운딩 높이(<code>vExtents.y</code>)만큼 올린 위치를 투영해 체력 바를 머리 위에 배치합니다.
두 함수 모두 체력 바가 갑자기 바뀌지 않도록 표시용 체력(<code>m_fPlayerHp</code>, <code>m_fTargetHp</code>)이 실제 비율을 따라가게 보간하며, 증가할 때는 빠르게(×0.5), 감소할 때는 느리게(×0.3) 따라갑니다.</p>
<details class="code-block">
<summary>UI_Battle.cpp <span class="file-badge">HP 바 월드→스크린 투영 (발췌)</span></summary><pre><code class="language-cpp">HRESULT CUI_Battle::ControlledPlayerInfo(const _float&amp; fTimeDelta) {
	_matrix WVPMatrix = PLAYERMANAGER-&gt;Get_pControledCombatPlayer()-&gt;Get_WorldMatrix() * m_pGameInstance-&gt;Get_TransformMatrix(CPipeLine::D3DTS_VIEW) * m_pGameInstance-&gt;Get_TransformMatrix(CPipeLine::D3DTS_PROJ);
	XMVECTOR vPos = WVPMatrix.r[3];
	vPos /= vPos.m128_f32[3];

	_uint iNumViewports = { 1 };
	D3D11_VIEWPORT Desc = { };
	m_pContext-&gt;RSGetViewports(&amp;iNumViewports, &amp;Desc);

	m_vPos.x = ((vPos.m128_f32[0] + 1.f) * 0.5f) * Desc.Width + Desc.TopLeftX;
	m_vPos.y = ((1.f - vPos.m128_f32[1]) * 0.5f) * Desc.Height + Desc.TopLeftY;

	m_pSubTransformCom[0]-&gt;Set_ProjPos(m_vPos);
	m_pSubTransformCom[5]-&gt;Set_ProjPos(_float2(m_vPos.x - 132.f, m_vPos.y - 6.f));

	_float fRatio = { 0.f };
	if (PLAYERMANAGER-&gt;Get_pControledCombatPlayer()) { fRatio = PLAYERMANAGER-&gt;Get_pControledCombatPlayer()-&gt;Get_HpRatio(); }
	if (m_fPlayerHp &lt; fRatio) { 
		m_fPlayerHp += fTimeDelta * 0.5f;
		if (fRatio &lt; m_fPlayerHp) { m_fPlayerHp = fRatio; }
	}
	else if (m_fPlayerHp &gt; fRatio) {
		m_fPlayerHp -= fTimeDelta * 0.3f;
		if (m_fPlayerHp &lt; fRatio) { m_fPlayerHp = fRatio; }
	}

	return S_OK;
}

HRESULT CUI_Battle::TargetMonsterInfo(const _float&amp; fTimeDelta) {
CCharacter* pTarget = PLAYERMANAGER-&gt;Get_pControledCombatPlayer()-&gt;Get_Target();
if (!pTarget || pTarget-&gt;Get_Dead() || !pTarget-&gt;Get_Render()) { m_bTargetRender = false; return S_OK; }

	CBounding* pBounding = pTarget-&gt;Get_pActorCollider()-&gt;Get_pBounding();
	switch (pTarget-&gt;Get_pActorCollider()-&gt;Get_Type()) {
		case CCollider::TYPE_AABB:
			if (!m_pGameInstance-&gt;Get_CullingFrustumPt()-&gt;Intersects(*static_cast&lt;CBounding_AABB*&gt;(pBounding)-&gt;Get_Desc())) { m_bTargetRender = false; return S_OK; }
			break;

		case CCollider::TYPE_OBB:
  			if (!m_pGameInstance-&gt;Get_CullingFrustumPt()-&gt;Intersects(*static_cast&lt;CBounding_OBB*&gt;(pBounding)-&gt;Get_Desc())) { m_bTargetRender = false; return S_OK; }
			break;

		case CCollider::TYPE_SPHERE:
			if (!m_pGameInstance-&gt;Get_CullingFrustumPt()-&gt;Intersects(*static_cast&lt;CBounding_Sphere*&gt;(pBounding)-&gt;Get_Desc())) { m_bTargetRender = false; return S_OK; }
			break;
	}

	_float3 vExtents = pTarget-&gt;Get_pActorCollider()-&gt;Get_vExtent();

	_matrix WorldMatrix = pTarget-&gt;Get_WorldMatrix();
	_matrix VPMatrix = m_pGameInstance-&gt;Get_TransformMatrix(CPipeLine::D3DTS_VIEW) * m_pGameInstance-&gt;Get_TransformMatrix(CPipeLine::D3DTS_PROJ);
	XMVECTOR vPos = WorldMatrix.r[3];
	XMVECTOR vPos2 = vPos;
	vPos.m128_f32[1] += vExtents.y;
	vPos = XMVector4Transform(vPos, VPMatrix);
	vPos /= vPos.m128_f32[3];

	vPos2.m128_f32[1] += vExtents.y * 2.f;
	vPos2 = XMVector4Transform(vPos2, VPMatrix);
	vPos2 /= vPos2.m128_f32[3];

	_uint iNumViewports = { 1 };
	D3D11_VIEWPORT Desc = { };
	m_pContext-&gt;RSGetViewports(&amp;iNumViewports, &amp;Desc);

	_float2 vTargetPos = { 0.f, 0.f }, vHpPos = { 0.f, 0.f };

	vTargetPos.x = ((vPos.m128_f32[0] + 1.f) * 0.5f) * Desc.Width + Desc.TopLeftX;
	vTargetPos.y = (((1.f - vPos.m128_f32[1]) * 0.5f) * Desc.Height + Desc.TopLeftY);

	vHpPos.x = ((vPos2.m128_f32[0] + 1.f) * 0.5f) * Desc.Width + Desc.TopLeftX + 75.f;
	vHpPos.y = (((1.f - vPos2.m128_f32[1]) * 0.5f) * Desc.Height + Desc.TopLeftY);

	m_pSubTransformCom[3]-&gt;Set_ProjPos(vTargetPos);
	m_pSubTransformCom[4]-&gt;Set_ProjPos(vHpPos);

	_float fRatio = pTarget ? pTarget-&gt;Get_HpRatio() : 0.f;
	if (m_fTargetHp &lt; fRatio) {
		m_fTargetHp += fTimeDelta * 0.5f;
		if (fRatio &lt; m_fTargetHp) { m_fTargetHp = fRatio; }
	}
	else if (m_fTargetHp &gt; fRatio) {
		m_fTargetHp -= fTimeDelta * 0.3f;
		if (m_fTargetHp &lt; fRatio) { m_fTargetHp = fRatio; }
	}

	m_bTargetRender = true;

	m_vTarget = vTargetPos;

	return S_OK;
}
</code></pre>
</details><h2 id="요리-ui">요리 UI</h2>
<p>요리 UI는 학습한 레시피를 카테고리별로 정렬해 버튼으로 보여 주고, 조리할 때 별 잡기 미니게임의 성공 횟수에 비례해 버프를 적용합니다.</p>
<p><code>Sort_Recipes</code>는 레시피 매니저에서 학습한 레시피를 카테고리별(<code>iIndex == -1</code>이면 전체)로 모아 정렬 맵에 담고, 스크롤 목록에 표시할 버튼 수(최대 8개)를 정한 뒤 화면에 바인딩합니다.
<code>Update_Recipes</code>는 스크롤 방향(<code>bCheck</code>)에 따라 피벗 인덱스를 옮겨 표시 목록을 갱신하고, 목록 끝에 닿으면 처음으로 순환합니다.</p>
<details class="code-block">
<summary>UI_Food.cpp <span class="file-badge">레시피 정렬·스크롤 (발췌)</span></summary><pre><code class="language-cpp">HRESULT CUI_Food::Update_Recipes(const _bool&amp; bCheck) {
	auto iter = m_pRecipes.begin();
	if (bCheck) {
		++m_iPivotIndex;
		if (m_iPivotIndex &gt; (_int)m_pRecipes.size() - m_pRecipeBtn[0]-&gt;Get_MaxIndex()) { m_iPivotIndex = 0; }
	}
	else {
		--m_iPivotIndex;
		if (m_iPivotIndex &lt; 0) { m_iPivotIndex = (_int)m_pRecipes.size() - m_pRecipeBtn[0]-&gt;Get_MaxIndex(); }
	}
	advance(iter, m_iPivotIndex);

	for (_uint i = 0; i &lt; m_pRecipeBtn[0]-&gt;Get_MaxIndex(); ++i) {
		CButton_Recipe::UI_BUTTON_RECIPE_DESC Desc = { };

		Desc.strRecipeTag = iter-&gt;first;
		Desc.pBoundRecipe = iter-&gt;second;
		m_pRecipeBtn[i]-&gt;Bind_Recipe(&amp;Desc);

		if (iter != m_pRecipes.end()) { ++iter; }
	}

	return S_OK;
}

HRESULT CUI_Food::Sort_Recipes(const _int&amp; iIndex) {
for (auto&amp; MyPair : m_pRecipes) { Safe_Release(MyPair.second); }
m_pRecipes.clear();

	if (iIndex == -1) { for (_uint i = 0; i &lt; CRecipe::RECIPE_END; ++i) { for (auto&amp; MyPair : *RECIPE_MANAGER-&gt;Get_LearnedRecipes(i)) { m_pRecipes.emplace(MyPair); Safe_AddRef(MyPair.second); } } }
	else { for (auto&amp; MyPair : *RECIPE_MANAGER-&gt;Get_LearnedRecipes(iIndex)) { m_pRecipes.emplace(MyPair); Safe_AddRef(MyPair.second); } }

	m_iSelectRecipe = 0;
	m_pRecipeBtn[0]-&gt;Set_MaxIndex((_uint)m_pRecipes.size() &gt;= 8 ? 8 : (_uint)m_pRecipes.size());
	m_pRecipeBtn[m_iSelectRecipe]-&gt;Select();
	m_iRecipeIndex = 0;
	m_iPivotIndex = 0;

	_uint iNumRecipes = m_pRecipeBtn[0]-&gt;Get_MaxIndex();
	if (iNumRecipes &gt; 8) { iNumRecipes = 8; }
	auto iter = m_pRecipes.begin();
	for (_uint i = 0; i &lt; iNumRecipes; ++i) {
		CButton_Recipe::UI_BUTTON_RECIPE_DESC Desc = { };

		Desc.strRecipeTag = iter-&gt;first;
		Desc.pBoundRecipe = iter-&gt;second;
		m_pRecipeBtn[i]-&gt;Bind_Recipe(&amp;Desc);

		if (iter != m_pRecipes.end()) { ++iter; }
	}

	return S_OK;
}
</code></pre>
</details><p><code>Apply_Buff</code>는 미니게임 성공 횟수(<code>iIndex</code>)를 받아, 선택한 레시피의 버프 타입(최대체력·공격력·방어력·관통)에 따라 효과량을 <code>0.2 × 성공 횟수</code> 비율로 계산합니다.
계산한 버프 정보를 버프 매니저에 넘겨 적용하고, 재료를 차감한 뒤 페이드·대사 연출과 함께 관련 UI를 닫습니다.</p>
<details class="code-block">
<summary>UI_Food.cpp <span class="file-badge">버프 적용 (발췌)</span></summary><pre><code class="language-cpp">void CUI_Food::Apply_Buff(const _uint&amp; iIndex) {
	m_pRecipeBtn[m_iSelectRecipe]-&gt;Deduct_Cooking_Ingredients();

	BUFF_INFO Buff = { };

	Buff.fDuration = m_pRecipeBtn[m_iSelectRecipe]-&gt;Get_Duration() * 60.f;

	switch (m_pRecipeBtn[m_iSelectRecipe]-&gt;Get_BuffType()) {
		case CRecipe::BUFF_MAXHP:
			Buff.iMaxHp = static_cast&lt;_uint&gt;(m_pRecipeBtn[m_iSelectRecipe]-&gt;Get_BuffEffect() * (0.2f * iIndex));
			break;

		case CRecipe::BUFF_DAMAGE:
			Buff.iDamage = static_cast&lt;_uint&gt;(m_pRecipeBtn[m_iSelectRecipe]-&gt;Get_BuffEffect() * (0.2f * iIndex));
			break;

		case CRecipe::BUFF_DEFENSE:
			Buff.iDefense = static_cast&lt;_uint&gt;(m_pRecipeBtn[m_iSelectRecipe]-&gt;Get_BuffEffect() * (0.2f * iIndex));
			break;

		case CRecipe::BUFF_PENETRATION:
			Buff.iPenetration = static_cast&lt;_uint&gt;(m_pRecipeBtn[m_iSelectRecipe]-&gt;Get_BuffEffect() * (0.2f * iIndex));
			break;
	}

	m_pGameInstance-&gt;Play_Sound(SOUND_UI, L&quot;SFX_MapleWhite&quot;, 1.f);
	BUFF_MANAGER-&gt;Apply_Buff_From_Food(&amp;Buff);

	CFade::FADE_DESC Desc = { };

	Desc.fFadeIn = 0.25f;
	Desc.fLifeTime = 1.5f;
	Desc.fFadeOut = 0.5f;

	Desc.bDialog = true;
	Desc.iSelectedScript = 1;

	Desc.bClose = true;
	Desc.iNumCloseUI = 3;
	Desc.eCloseID[0] = UI_INN;
	Desc.eCloseID[1] = UI_FOOD;
	Desc.eCloseID[2] = UI_STARCATCH;

	FAILED_CHECK(m_pGameInstance-&gt;UI_Opening_Routine(UI_FADE, &amp;Desc));
}
</code></pre>
</details><h2 id="별-잡기-미니게임">별 잡기 미니게임</h2>
<p>조리 성공도를 결정하는 별 잡기(StarCatch) 미니게임입니다.
게이지 위를 왕복하는 별을 정해진 범위 안에서 멈추면 성공이며, 성공할수록 판정 범위는 좁아지고 별은 빨라져 난이도가 올라갑니다.</p>
<p><code>Priority_Update</code>에서는 프레임 애니메이션(시작·타임·정지·성공·실패)을 상태 기계처럼 전환하고, 고정 상태(<code>m_bFix[1]</code>)에서는 별의 위치 비율(<code>m_fStarRatio</code>)을 성공 횟수에 비례한 속도로 0과 1 사이에서 왕복시킵니다.
<code>StarCatchRange</code>는 성공 횟수가 늘수록 판정 범위(<code>m_fRange</code>)를 좁히고, <code>CheckStarCatch</code>는 정지 버튼을 누른 순간 별이 중앙 판정 범위 안에 있으면 성공(5회 성공 시 최종 성공), 벗어나 있으면 실패로 처리합니다.</p>
<details class="code-block">
<summary>UI_StarCatch.cpp <span class="file-badge">판정 범위·성공 판정 (발췌)</span></summary><pre><code class="language-cpp">void CUI_StarCatch::StarCatchRange() {
    m_fRange = 0.3f - (0.04f * m_iSuccess);

    m_pSubTransformCom[11]-&gt;Set_Scaling(454.f * m_fRange, 44.f, 1.f);
    m_pSubTransformCom[11]-&gt;Set_ProjPos(_float2(960.f, 663.f));
}

void CUI_StarCatch::CheckStarCatch() {
if (m_tFrames[TEX_START].bEnable) { return; }

    if (0.5f - (m_fRange * 0.5f) &lt; m_fStarRatio &amp;&amp; m_fStarRatio &lt; 0.5f + (m_fRange * 0.5f)) {
        ++m_iSuccess;
        m_bFix[1] = false;
        m_pSubTransformCom[3]-&gt;Set_ProjPos(_float2(757.f + (406.f * m_fStarRatio), 663.f));
        m_tFrames[TEX_STOP].bEnable = true;
        m_tFrames[TEX_PLUS].bEnable = true;
        m_tFrames[TEX_PLUS].fTimeAcc = 0.f;
        m_tFrames[TEX_PLUS].iCurrentFrame = 0;
        m_tFrames[TEX_TIME].bEnable = false;
        m_tFrames[TEX_TIME].fTimeAcc = 0.f;
        m_tFrames[TEX_TIME].iCurrentFrame = 0;
        m_eButtonState[BUTTON_STOP] = STATE_DISABLE;
        m_pGameInstance-&gt;Play_Sound(SOUND_UI, L&quot;SFX_EnchantStarPerfect&quot;, 1.f);
    }
    else {
        m_bFix[1] = false;
        m_tFrames[TEX_FAIL].bEnable = true;
        m_tFrames[TEX_TIME].bEnable = false;
        m_tFrames[TEX_TIME].fTimeAcc = 0.f;
        m_pGameInstance-&gt;Play_Sound(SOUND_UI, L&quot;SFX_EnchantStarMiss&quot;, 1.f);
        m_pGameInstance-&gt;Play_Sound(SOUND_UI, L&quot;SFX_EnchantFail&quot;, 1.f);
    }
}
</code></pre>
</details><h2 id="버프-매니저">버프 매니저</h2>
<p>음식·개인·팀·무기·방어구·장신구 등 여러 출처의 버프를 한곳에서 통합 관리하는 싱글톤 매니저입니다.
출처별 버프를 따로 보관하고, 버프가 적용·해제될 때마다 <code>Calc_Buff_Total</code>로 플레이어별 총합을 다시 계산합니다.</p>
<details class="code-block">
<summary>Buff_Manager.h <span class="file-badge">버프 매니저 클래스 구조</span></summary><pre><code class="language-cpp">#pragma once
#include &quot;Client_Defines.h&quot;
#include &quot;Base.h&quot;
#include &quot;Player.h&quot;

#define BUFF_MANAGER CBuff_Manager::Get_Instance()

BEGIN(Engine)
class CGameInstance;
END

BEGIN(Client)

class CBuff_Manager final : public CBase {
NO_COPY(CBuff_Manager)

public:
enum BUFF_TYPE { BUFF_FOOD, BUFF_PERSONAL, BUFF_TEAM, BUFF_WEAPON, BUFF_ARMOR, BUFF_ACCESSORY, BUFF_END };

private:
CBuff_Manager() = default;
virtual ~CBuff_Manager() = default;

public:
static CBuff_Manager*						Get_Instance();
static _uint								Destroy_Instance();

public:
HRESULT										Apply_Buff_From_Food(const BUFF_INFO* pInfo);
HRESULT										Apply_Buff_To_Target(const CPlayer::PLAYER_TYPE eType, const BUFF_INFO* pInfo);
HRESULT										Apply_Buff_To_Team(const BUFF_INFO* pInfo);
HRESULT										Equip_Weapon(const CPlayer::PLAYER_TYPE eType, const BUFF_INFO* pInfo);
HRESULT										Equip_Armor(const CPlayer::PLAYER_TYPE eType, const BUFF_INFO* pInfo);
HRESULT										Equip_Accessory(const CPlayer::PLAYER_TYPE eType, const BUFF_INFO* pInfo);

public:
const _uint&amp;								Get_Buff_MaxHp(const CPlayer::PLAYER_TYPE&amp; eType);
const _uint&amp;								Get_Buff_Damage(const CPlayer::PLAYER_TYPE&amp; eType);
const _uint&amp;								Get_Buff_Defense(const CPlayer::PLAYER_TYPE&amp; eType);
const _uint&amp;								Get_Buff_Penetration(const CPlayer::PLAYER_TYPE&amp; eType);
const BUFF_INFO&amp;							Get_Buff_Info(const CPlayer::PLAYER_TYPE&amp; eType);
const BUFF_INFO&amp;							Get_Info_Weapon(const CPlayer::PLAYER_TYPE&amp; eType);
const BUFF_INFO&amp;							Get_Info_Armor(const CPlayer::PLAYER_TYPE&amp; eType);
const BUFF_INFO&amp;							Get_Info_Accessory(const CPlayer::PLAYER_TYPE&amp; eType);
const BUFF_INFO&amp;							Get_Info_Food() { return m_tBuff_Food; }

public:
const _float								Get_Remaining_Food_Buff_Duration_Percent();
const _float								Get_Remaining_Personal_Buff_Duration_Percent(const CPlayer::PLAYER_TYPE&amp; eType);
const _float								Get_Remaining_Team_Buff_Duration_Percent();

public:
void										Clear_Battle_Buff_Target(const CPlayer::PLAYER_TYPE&amp; eType);
void										Clear_Battle_Buff_All();

public:
HRESULT										Update(const _float&amp; fTimeDelta);

public:
HRESULT										Initialize_Buff_Manager();
virtual void								Free() override;

private:
HRESULT										Calc_Buff_Total();

private:
static CBuff_Manager*						m_pInstance;
Engine::CGameInstance*						m_pGameInstance = { nullptr };

	BUFF_INFO									m_tBuff_Food = { };
	BUFF_INFO									m_tBuff_Team = { };
	BUFF_INFO									m_tBuff_Personal[CPlayer::PLAYER_END] = { };

	BUFF_INFO									m_tBuff_Weapon[CPlayer::PLAYER_END] = { };
	BUFF_INFO									m_tBuff_Armor[CPlayer::PLAYER_END] = { };
	BUFF_INFO									m_tBuff_Accessory[CPlayer::PLAYER_END] = { };

	BUFF_INFO									m_tBuff_Total[CPlayer::PLAYER_END] = { };
};

END
</code></pre>
</details><p><code>Apply_Buff_From_Food</code> 등의 적용 함수는 해당 출처 슬롯에 버프 정보를 복사하고 지속 시간을 초기화한 뒤 총합을 다시 계산합니다.
<code>Update</code>는 지속 시간이 있는 버프(음식·팀·개인)의 타이머를 전역 타임스케일에 맞춰 줄이고, 만료되면 총합을 다시 계산합니다.
<code>Calc_Buff_Total</code>은 이전에 더해 둔 최대체력 버프를 먼저 빼고 만료된 출처를 정리한 뒤, 모든 출처의 스탯을 합산해 플레이어별 총합을 갱신하고 최대체력 증가분을 다시 반영합니다.</p>
<details class="code-block">
<summary>Buff_Manager.cpp <span class="file-badge">버프 합산·갱신 구현</span></summary><pre><code class="language-cpp">#include &quot;stdafx.h&quot;
#include &quot;Buff_Manager.h&quot;
#include &quot;GameInstance.h&quot;
#include &quot;Player_Manager.h&quot;

CBuff_Manager* CBuff_Manager::m_pInstance = { nullptr };

CBuff_Manager* CBuff_Manager::Get_Instance() {
if (!m_pInstance) { m_pInstance = new CBuff_Manager(); m_pInstance-&gt;Initialize_Buff_Manager(); }

	return m_pInstance;
}

_uint CBuff_Manager::Destroy_Instance() {
_uint iRefCnt = { 0 };

	if (m_pInstance) {
		iRefCnt = m_pInstance-&gt;Release();
		if (iRefCnt == 0) { m_pInstance = nullptr; }
	}

	return iRefCnt;
}

HRESULT CBuff_Manager::Apply_Buff_From_Food(const BUFF_INFO* pInfo) {
memcpy(&amp;m_tBuff_Food, pInfo, sizeof(BUFF_INFO));
m_tBuff_Food.fTimeAcc = m_tBuff_Food.fDuration;

	return Calc_Buff_Total();;
}

HRESULT CBuff_Manager::Apply_Buff_To_Target(const CPlayer::PLAYER_TYPE eType, const BUFF_INFO* pInfo) {
memcpy(&amp;m_tBuff_Personal[eType], pInfo, sizeof(BUFF_INFO));
m_tBuff_Personal[eType].fTimeAcc = m_tBuff_Personal[eType].fDuration;

	return Calc_Buff_Total();;
}

HRESULT CBuff_Manager::Apply_Buff_To_Team(const BUFF_INFO* pInfo) {
memcpy(&amp;m_tBuff_Team, pInfo, sizeof(BUFF_INFO));
m_tBuff_Team.fTimeAcc = m_tBuff_Team.fDuration;

	return Calc_Buff_Total();;
}

HRESULT CBuff_Manager::Equip_Weapon(const CPlayer::PLAYER_TYPE eType, const BUFF_INFO* pInfo) {
memcpy(&amp;m_tBuff_Weapon[eType], pInfo, sizeof(BUFF_INFO));

	return Calc_Buff_Total();
}

HRESULT CBuff_Manager::Equip_Armor(const CPlayer::PLAYER_TYPE eType, const BUFF_INFO* pInfo) {
memcpy(&amp;m_tBuff_Armor[eType], pInfo, sizeof(BUFF_INFO));

	return Calc_Buff_Total();;
}

HRESULT CBuff_Manager::Equip_Accessory(const CPlayer::PLAYER_TYPE eType, const BUFF_INFO* pInfo) {
memcpy(&amp;m_tBuff_Accessory, pInfo, sizeof(BUFF_INFO));

	return Calc_Buff_Total();;
}

const _uint&amp; CBuff_Manager::Get_Buff_MaxHp(const CPlayer::PLAYER_TYPE&amp; eType) {
return m_tBuff_Total[eType].iMaxHp;
}

const _uint&amp; CBuff_Manager::Get_Buff_Damage(const CPlayer::PLAYER_TYPE&amp; eType) {
return m_tBuff_Total[eType].iDamage;
}

const _uint&amp; CBuff_Manager::Get_Buff_Defense(const CPlayer::PLAYER_TYPE&amp; eType) {
return m_tBuff_Total[eType].iDefense;
}

const _uint&amp; CBuff_Manager::Get_Buff_Penetration(const CPlayer::PLAYER_TYPE&amp; eType) {
return m_tBuff_Total[eType].iPenetration;
}

const BUFF_INFO&amp; CBuff_Manager::Get_Buff_Info(const CPlayer::PLAYER_TYPE&amp; eType) {
return m_tBuff_Total[eType];
}

const BUFF_INFO&amp; CBuff_Manager::Get_Info_Weapon(const CPlayer::PLAYER_TYPE&amp; eType) {
return m_tBuff_Weapon[eType];
}

const BUFF_INFO&amp; CBuff_Manager::Get_Info_Armor(const CPlayer::PLAYER_TYPE&amp; eType) {
return m_tBuff_Armor[eType];
}

const BUFF_INFO&amp; CBuff_Manager::Get_Info_Accessory(const CPlayer::PLAYER_TYPE&amp; eType) {
return m_tBuff_Accessory[eType];
}

const _float CBuff_Manager::Get_Remaining_Food_Buff_Duration_Percent() {
if (m_tBuff_Food.fDuration == 0) { return 0.f; }

	return m_tBuff_Food.fTimeAcc / m_tBuff_Food.fDuration;
}

const _float CBuff_Manager::Get_Remaining_Personal_Buff_Duration_Percent(const CPlayer::PLAYER_TYPE&amp; eType) {
if (m_tBuff_Personal[eType].fDuration == 0) { return 0.f; }

	return m_tBuff_Personal[eType].fTimeAcc / m_tBuff_Personal[eType].fDuration;
}

const _float CBuff_Manager::Get_Remaining_Team_Buff_Duration_Percent() {
if (m_tBuff_Team.fDuration == 0) { return 0.f; }

	return m_tBuff_Team.fTimeAcc / m_tBuff_Team.fDuration;
}

void CBuff_Manager::Clear_Battle_Buff_Target(const CPlayer::PLAYER_TYPE&amp; eType) {
if (m_tBuff_Personal[eType].iMaxHp &gt; 0) { PLAYERMANAGER-&gt;Add_MaxHP(eType, -(_int)m_tBuff_Personal[eType].iMaxHp); }
memset(&amp;m_tBuff_Personal[eType], 0, sizeof(BUFF_INFO));
}

void CBuff_Manager::Clear_Battle_Buff_All() {
for (_uint i = 0; i &lt; CPlayer::PLAYER_END; ++i) {
Clear_Battle_Buff_Target((CPlayer::PLAYER_TYPE)i);
if (m_tBuff_Team.iMaxHp &gt; 0) { PLAYERMANAGER-&gt;Add_MaxHP((CPlayer::PLAYER_TYPE)i, -(_int)m_tBuff_Team.iMaxHp); }
}

	memset(&amp;m_tBuff_Team, 0, sizeof(BUFF_INFO));
}

HRESULT CBuff_Manager::Update(const _float&amp; fTimeDelta) {
const _float fCalcTimeDelta = fTimeDelta * m_pGameInstance-&gt;Get_GlobalTimeScale();

	if (m_tBuff_Food.fTimeAcc &gt; 0.f) { m_tBuff_Food.fTimeAcc -= fCalcTimeDelta; if (m_tBuff_Food.fTimeAcc &lt; 0.f) { Calc_Buff_Total(); } }
	if (m_tBuff_Team.fTimeAcc &gt; 0.f) { m_tBuff_Team.fTimeAcc -= fCalcTimeDelta; if (m_tBuff_Team.fTimeAcc &lt; 0.f) { Calc_Buff_Total(); } }
	for (_uint i = 0; i &lt; CPlayer::PLAYER_END; ++i) { if (m_tBuff_Personal[i].fTimeAcc &gt; 0.f) { m_tBuff_Personal[i].fTimeAcc -= fCalcTimeDelta; if (m_tBuff_Personal[i].fTimeAcc &lt; 0.f) { ZeroMemory(&amp;m_tBuff_Personal[i], sizeof(BUFF_INFO)); Calc_Buff_Total(); } } }

	return S_OK;
}

HRESULT CBuff_Manager::Initialize_Buff_Manager() {
m_pGameInstance = CGameInstance::GetInstance();
Safe_AddRef(m_pGameInstance);

	return S_OK;
}

void CBuff_Manager::Free() {
Safe_Release(m_pGameInstance);
}

HRESULT CBuff_Manager::Calc_Buff_Total() {
for (_uint i = 0; i &lt; CPlayer::PLAYER_END; ++i) {
if (m_tBuff_Total[i].iMaxHp &gt; 0) { PLAYERMANAGER-&gt;Add_MaxHP((CPlayer::PLAYER_TYPE)i, -(_int)m_tBuff_Total[i].iMaxHp); }

		if (m_tBuff_Food.fTimeAcc &lt;= 0.f) { ZeroMemory(&amp;m_tBuff_Food, sizeof(BUFF_INFO)); }
		if (m_tBuff_Team.fTimeAcc &lt;= 0.f) { ZeroMemory(&amp;m_tBuff_Team, sizeof(BUFF_INFO)); }

		m_tBuff_Total[i].iMaxHp = m_tBuff_Food.iMaxHp + m_tBuff_Team.iMaxHp + m_tBuff_Personal[i].iMaxHp + m_tBuff_Weapon[i].iMaxHp + m_tBuff_Armor[i].iMaxHp + m_tBuff_Accessory[i].iMaxHp;
		m_tBuff_Total[i].iDamage = m_tBuff_Food.iDamage + m_tBuff_Team.iDamage + m_tBuff_Personal[i].iDamage + m_tBuff_Weapon[i].iDamage + m_tBuff_Armor[i].iDamage + m_tBuff_Accessory[i].iDamage;
		m_tBuff_Total[i].iDefense = m_tBuff_Food.iDefense + m_tBuff_Team.iDefense + m_tBuff_Personal[i].iDefense + m_tBuff_Weapon[i].iDefense + m_tBuff_Armor[i].iDefense + m_tBuff_Accessory[i].iDefense;
		m_tBuff_Total[i].iPenetration = m_tBuff_Food.iPenetration + m_tBuff_Team.iPenetration + m_tBuff_Personal[i].iPenetration + m_tBuff_Weapon[i].iPenetration + m_tBuff_Armor[i].iPenetration + m_tBuff_Accessory[i].iPenetration;

		if (m_tBuff_Total[i].iMaxHp &gt; 0) { PLAYERMANAGER-&gt;Add_MaxHP((CPlayer::PLAYER_TYPE)i, m_tBuff_Total[i].iMaxHp); }
	}

	return S_OK;
}
</code></pre>
</details><h2 id="사운드-매니저">사운드 매니저</h2>
<p>FMOD 기반 사운드 매니저입니다.
Master 아래에 BGM·Voice·SFX 그룹을 두고, SFX 아래에 다시 UI·게임·캐릭터별(SFX_ALPEN, SFX_SHIONNE 등) 하위 그룹을 둔 계층형 채널 그룹으로 구성해, 그룹 단위로 볼륨·음소거·일시정지를 제어할 수 있게 했습니다.</p>
<details class="code-block">
<summary>Sound_Manager.h <span class="file-badge">사운드 매니저 클래스 구조</span></summary><pre><code class="language-cpp">#include &quot;Base.h&quot;
#include &quot;Engine_Defines.h&quot;
#include &lt;codecvt&gt;

BEGIN(Engine)

class CSound_Manager final : public CBase {
public:
enum SOUNDGROUP {
MASTER,
BGM,
VOICE,
SFX,
SFX_UI,
SFX_GAME,
SFX_GAME_SUB,
SFX_ALPEN,
SFX_SHIONNE,
SFX_LINWELL,
SFX_LAW,
MAX_GROUPS
};
struct Group {
ChannelGroup* pGroup = {nullptr};
_bool isMuted = {false};
_bool isPaused = {false};
float fVolume = {1.f};
};

    struct SoundChannelInfo {
        Channel* pChannel = { nullptr };
        _tchar szSoundKey[MAX_PATH] = { L&quot;&quot; };
        _float fDuration = { 0.f };
        _float fTimeAcc = { 0.f };
    };

private:
CSound_Manager() = default;
virtual ~CSound_Manager() = default;

public:
void Update_Sound_Manager(const _float&amp; fTimeDelta);

public:
HRESULT CheckDuplication_PlaySound(CHANNELID eID, const _tchar* pSoundKey, const _float&amp; fVolume, const _float3* pPos = nullptr);
_bool isPlay(CHANNELID eID, const _tchar* pSoundKey);
_bool isPlayAnySound();
_uint Get_Position(CHANNELID eID, const _tchar* pSoundKey);
HRESULT Play(CHANNELID eID, const _tchar* pSoundKey, const _float&amp; fVolume, const _float3* pPos = nullptr, const _uint&amp; iPosition = 0, const _float&amp; fMaxDist = SOUND_MAX_DISTANCE);
HRESULT PlayWithDuration(CHANNELID eID, const _tchar* pSoundKey, const _float&amp; fVolume, const _float&amp; fDuration = 1.f, const _bool&amp; bLoop = false, const _float3* pPos = nullptr, const _float&amp; fMaxDist = SOUND_MAX_DISTANCE);
HRESULT Stop(CHANNELID eID);
HRESULT Stop(CHANNELID eID, const _tchar* pSoundKey);
HRESULT StopLoop(CHANNELID eID);
HRESULT StopAll();

public:
HRESULT Set_Volume(CHANNELID eID, const _float&amp; fVolume);
HRESULT Load_SoundFile(const _tchar* pSoundKey, const _tchar* pSoundFile, const _bool&amp; is3D = false);
HRESULT Load_SoundFolder(const _tchar* pSoundFolder, const _tchar* pExtension, const _bool&amp; is3D = false);
HRESULT Set_Listener(const _float3&amp; vPos, const _float3&amp; vLook, const _float3&amp; vUp, const _float3&amp; vVelocity = _float3(0.f, 0.f, 0.f));

public:
HRESULT Pause_Group(const SOUNDGROUP&amp; eGroup);
HRESULT Resume_Group(const SOUNDGROUP&amp; eGroup);
HRESULT Mute_Group(const SOUNDGROUP&amp; eGroup, const _bool&amp; isMuted);
HRESULT Set_Group_Volume(const SOUNDGROUP&amp; eGroup, const _float&amp; fVolume);
HRESULT Set_Pitch(const SOUNDGROUP&amp; eGroup, const _float&amp; fPitch);

public:
static CSound_Manager* Create();
virtual void Free() override;

private:
HRESULT Initialize_Sound_Manager();

private:
Sound* Find_Sound(const _tchar* pSoundKey);
void Find_SoundGroup(const CHANNELID&amp; eID, _Out_ _uint&amp; iIndex);

private:
map&lt;const _wstring, Sound*&gt; m_Sounds;
Channel* m_pChannels[MAX_CHANNEL] = {nullptr};
System* m_pSystem = {nullptr};

    Group m_SoundGroups[MAX_GROUPS] = {};

    _float3 m_ChannelPos[MAX_CHANNEL] = {_float3(0.f, 0.f, 0.f)};

    wstring_convert&lt;codecvt_utf8_utf16&lt;_tchar&gt;&gt; m_Converter;

    vector&lt;SoundChannelInfo&gt; m_PlayingSounds;
};

END
</code></pre>
</details><p><code>Initialize_Sound_Manager</code>는 채널 그룹을 생성하고 <code>addGroup</code>으로 계층을 연결합니다.
<code>Load_SoundFolder</code>는 폴더를 재귀적으로 순회하며 확장자가 맞는 파일을 로드하고, 2D/3D 여부에 따라 태그에 접미사(<code>_2D</code> / <code>_3D</code>)를 붙여 사운드 키로 등록합니다.
<code>Play</code>는 사운드를 재생할 때 위치 정보가 있으면 3D 감쇠(min/max distance)를 설정하고, BGM은 루프 모드로 재생합니다.
<code>PlayWithDuration</code>은 지정한 시간이 지나면 자동으로 멈추도록 재생 중인 채널을 <code>m_PlayingSounds</code>에 기록하고, <code>Update_Sound_Manager</code>가 매 프레임 누적 시간을 확인해 만료된 채널을 정지·제거합니다.
<code>CheckDuplication_PlaySound</code>는 같은 사운드가 이미 재생 중이면 다시 재생하지 않도록 그룹 내 채널을 검사합니다.</p>
<details class="code-block">
<summary>Sound_Manager.cpp <span class="file-badge">FMOD 사운드 매니저 구현</span></summary><pre><code class="language-cpp">#include &quot;Sound_Manager.h&quot;
#include &lt;iostream&gt;

void CSound_Manager::Update_Sound_Manager(const _float&amp; fTimeDelta) {
for (auto iter = m_PlayingSounds.begin(); iter != m_PlayingSounds.end(); ) {
(*iter).fTimeAcc += fTimeDelta;

        if ((*iter).fTimeAcc &gt;= (*iter).fDuration) {
            _bool isPlaying = { false };
            (*iter).pChannel-&gt;isPlaying(&amp;isPlaying);
            if (isPlaying) { (*iter).pChannel-&gt;stop(); }
            iter = m_PlayingSounds.erase(iter);
        }
        else { ++iter; }
    }

    m_pSystem-&gt;update();
}

HRESULT CSound_Manager::CheckDuplication_PlaySound(CHANNELID eID, const _tchar* pSoundKey, const _float&amp; fVolume, const _float3* pPos) {
m_pSystem-&gt;update();

    Sound* pSound = Find_Sound(pSoundKey);
    NULL_CHECK_RETURN(pSound, E_FAIL);

    _uint iIndex = {0};
    Find_SoundGroup(eID, iIndex);

    _int iNumChannels{};
    m_SoundGroups[iIndex].pGroup-&gt;getNumChannels(&amp;iNumChannels);

    for (int i = 0; i &lt; iNumChannels; ++i) {
        Channel* pChannel = nullptr;
        m_SoundGroups[iIndex].pGroup-&gt;getChannel(i, &amp;pChannel);

        Sound* currentSound = nullptr;
        pChannel-&gt;getCurrentSound(&amp;currentSound);

        if (currentSound == pSound) {
            return S_OK;
        }
    }

    Play(eID, pSoundKey, fVolume, pPos);

    return S_OK;
}

_bool CSound_Manager::isPlay(CHANNELID eID, const _tchar* pSoundKey) {
m_pSystem-&gt;update();

    Sound* pSound = Find_Sound(pSoundKey);
    if (pSound == nullptr)
        return false;

    _uint iIndex = {0};
    Find_SoundGroup(eID, iIndex);

    _int iNumChannels{};
    m_SoundGroups[iIndex].pGroup-&gt;getNumChannels(&amp;iNumChannels);

    for (int i = 0; i &lt; iNumChannels; ++i) {
        Channel* pChannel = nullptr;
        m_SoundGroups[iIndex].pGroup-&gt;getChannel(i, &amp;pChannel);

        Sound* currentSound = nullptr;
        pChannel-&gt;getCurrentSound(&amp;currentSound);

        if (currentSound == pSound) {
            return true;
        }
    }

    return false;
}

_bool CSound_Manager::isPlayAnySound() {
m_pSystem-&gt;update();

    for (_uint i = 0; i &lt; MAX_CHANNEL; ++i) {
        _uint iIndex = {0};
        Find_SoundGroup((CHANNELID)i, iIndex);

        _int iNumChannels{};
        m_SoundGroups[iIndex].pGroup-&gt;getNumChannels(&amp;iNumChannels);

        if (iNumChannels)
            return true;
    }

    return false;
}

_uint CSound_Manager::Get_Position(CHANNELID eID, const _tchar* pSoundKey) {
m_pSystem-&gt;update();

    Sound* pSound = Find_Sound(pSoundKey);
    if (!pSound)
        return 0;

    _uint iIndex = {0};
    Find_SoundGroup(eID, iIndex);

    _int iNumChannels{};
    m_SoundGroups[iIndex].pGroup-&gt;getNumChannels(&amp;iNumChannels);

    for (int i = 0; i &lt; iNumChannels; ++i) {
        Channel* pChannel = nullptr;
        m_SoundGroups[iIndex].pGroup-&gt;getChannel(i, &amp;pChannel);

        Sound* currentSound = nullptr;
        pChannel-&gt;getCurrentSound(&amp;currentSound);

        if (currentSound == pSound) {
            _uint position = 0;
            pChannel-&gt;getPosition(&amp;position, FMOD_TIMEUNIT_MS);
            return position;
        }
    }

    return 0;   
}

HRESULT CSound_Manager::Play(CHANNELID eID, const _tchar* pSoundKey, const _float&amp; fVolume, const _float3* pPos, const _uint&amp; iPosition, const _float&amp; fMaxDist) {
Sound* pSound = Find_Sound(pSoundKey);
NULL_CHECK_RETURN(pSound, E_FAIL);

    // 사운드 재생 (Paused 상태로 시작하여 속성 세팅 후 재생)
    m_pSystem-&gt;playSound(pSound, nullptr, false, &amp;m_pChannels[eID]);
    if (iPosition) {
        m_pChannels[eID]-&gt;setPosition(iPosition, FMOD_TIMEUNIT_MS);
    }

    // 3D 사운드 처리 (위치 정보가 있을 경우)
    if (pPos) {
        m_ChannelPos[eID] = *pPos;
        // 3D 위치 및 속도 설정
        m_pChannels[eID]-&gt;set3DAttributes(reinterpret_cast&lt;const FMOD_VECTOR*&gt;(&amp;m_ChannelPos[eID]), nullptr);

        float fMinDist = 3.f;

        // 거리 감쇠 설정
        m_pChannels[eID]-&gt;set3DMinMaxDistance(fMinDist, fMaxDist);
        m_pChannels[eID]-&gt;set3DConeSettings(360.f, 360.f, 1.0f); // 모든 방향에서 소리 발생, 외부에서도 감쇠 없이 소리 유지
    }
    if (eID == SOUND_BGM) {
        m_pChannels[eID]-&gt;setMode(FMOD_LOOP_NORMAL);
    }
    else {
        m_pChannels[eID]-&gt;setChannelGroup(m_SoundGroups[SFX].pGroup);
    }

    // 채널 그룹 할당 및 볼륨 설정
    _uint iIndex = {0};

    Find_SoundGroup(eID, iIndex);

    m_pChannels[eID]-&gt;setVolume(fVolume);
    m_pChannels[eID]-&gt;setChannelGroup(m_SoundGroups[iIndex].pGroup);
    m_pSystem-&gt;update();

    return S_OK;
}

HRESULT CSound_Manager::PlayWithDuration(CHANNELID eID, const _tchar* pSoundKey, const _float&amp; fVolume, const _float&amp; fDuration, const _bool&amp; bLoop, const _float3* pPos, const _float&amp; fMaxDist) {
FAILED_CHECK_RETURN(Play(eID, pSoundKey, fVolume, pPos, 0, fMaxDist), E_FAIL);

    if (bLoop) { m_pChannels[eID]-&gt;setMode(FMOD_LOOP_NORMAL); }
    else { m_pChannels[eID]-&gt;setMode(FMOD_LOOP_OFF); }

    if (fDuration &gt; 0.f) {
        SoundChannelInfo SoundInfo = { };
        SoundInfo.pChannel = m_pChannels[eID];
        wcsncpy_s(SoundInfo.szSoundKey, pSoundKey, MAX_PATH);
        SoundInfo.fDuration = fDuration;

        m_PlayingSounds.push_back(SoundInfo);
    }

    return S_OK;
}

HRESULT CSound_Manager::Stop(CHANNELID eID) {
m_pChannels[eID]-&gt;stop();

    return S_OK;
}

HRESULT CSound_Manager::Stop(CHANNELID eID, const _tchar* pSoundKey) {
Sound* pSound = Find_Sound(pSoundKey);
if (!pSound) { return E_FAIL; }

    _uint iIndex = { 0 };
    Find_SoundGroup(eID, iIndex);

    _int iNumChannels = { 0 };
    m_SoundGroups[iIndex].pGroup-&gt;getNumChannels(&amp;iNumChannels);

    for (_uint i = 0; i &lt; iNumChannels; ++i) {
        Channel* pChannel = { nullptr };
        m_SoundGroups[iIndex].pGroup-&gt;getChannel(i, &amp;pChannel);

        Sound* pCurrentSound = { nullptr };
        pChannel-&gt;getCurrentSound(&amp;pCurrentSound);

        if (pCurrentSound == pSound) {
            pChannel-&gt;stop();
            return S_OK;
        }
    }

    return E_FAIL;
}

HRESULT CSound_Manager::StopLoop(CHANNELID eID) {
NULL_CHECK_RETURN(m_SoundGroups[eID].pGroup, E_FAIL);

    int iNumChannels = 0;
    m_SoundGroups[eID].pGroup-&gt;getNumChannels(&amp;iNumChannels);

    for (int i = 0; i &lt; iNumChannels; ++i) {
        Channel* pChannel = { nullptr };
        m_SoundGroups[eID].pGroup-&gt;getChannel(i, &amp;pChannel);

        if (!pChannel) { continue; }

        FMOD_MODE mode = { };
        pChannel-&gt;getMode(&amp;mode);

        if (mode &amp; FMOD_LOOP_NORMAL) {
            pChannel-&gt;stop();

            for (auto iter = m_PlayingSounds.begin(); iter != m_PlayingSounds.end(); ) {
                if (iter-&gt;pChannel == pChannel) { iter = m_PlayingSounds.erase(iter); }
                else { ++iter; }
            }
        }
    }

    return S_OK;
}

HRESULT CSound_Manager::StopAll() {
for (_uint i = 0; i &lt; MAX_CHANNEL; ++i) {
m_pChannels[i]-&gt;stop();
}

    return S_OK;
}

HRESULT CSound_Manager::Set_Volume(CHANNELID eID, const _float&amp; fVolume) {
m_pChannels[eID]-&gt;setVolume(fVolume);
m_pSystem-&gt;update();

    return S_OK;
}

HRESULT CSound_Manager::Load_SoundFile(const _tchar* pSoundKey, const _tchar* pSoundFile, const _bool&amp; is3D) {
Sound* pSound = {nullptr};
FMOD_MODE iMode = is3D ? (FMOD_3D | FMOD_3D_LINEARROLLOFF) : FMOD_DEFAULT;

    FMOD_RESULT eRes = m_pSystem-&gt;createSound(m_Converter.to_bytes(pSoundFile).c_str(), iMode, nullptr, &amp;pSound);
    if (eRes == FMOD_OK) {
        m_Sounds.emplace(pSoundKey, pSound);
    }
    else {
        wcout &lt;&lt; pSoundKey &lt;&lt; endl;
        return E_FAIL;
    }

    m_pSystem-&gt;update();

    return S_OK;
}

HRESULT CSound_Manager::Load_SoundFolder(const _tchar* pSoundFolder, const _tchar* pExtension, const _bool&amp; is3D) {
WIN32_FIND_DATA FindFileData = {};
HANDLE hFind = FindFirstFile((_wstring(pSoundFolder) + L&quot;/*&quot;).c_str(), &amp;FindFileData);

    if (hFind == INVALID_HANDLE_VALUE) {
        MSG_BOX(&quot;Failed to Open Directory&quot;);
        return E_FAIL;
    }

    do {
        _wstring strFileName = FindFileData.cFileName;

        if (strFileName == L&quot;.&quot; || strFileName == L&quot;..&quot;) {
            continue;
        }

        _wstring strFullPath = pSoundFolder;
        if (strFullPath.back() != L&#39;/&#39;) {
            strFullPath += L&#39;/&#39;;
        }
        strFullPath += strFileName;

        if (FindFileData.dwFileAttributes &amp; FILE_ATTRIBUTE_DIRECTORY) {
            Load_SoundFolder(strFullPath.c_str(), pExtension, is3D);
        }
        else {
            _tchar szExtension[_MAX_EXT] = L&quot;&quot;;
            _tchar szTag[MAX_PATH] = L&quot;&quot;;
            _wsplitpath_s(strFileName.c_str(), nullptr, 0, nullptr, 0, szTag, MAX_PATH, szExtension, _MAX_EXT);

            if (!is3D) {
                lstrcat(szTag, L&quot;_2D&quot;);
            }
            else {
                lstrcat(szTag, L&quot;_3D&quot;);
            }

            if (_wcsicmp(szExtension, pExtension) == 0) {
                Load_SoundFile(szTag, strFullPath.c_str(), is3D);
            }
        }

    } while (FindNextFile(hFind, &amp;FindFileData) != 0);

    FindClose(hFind);

    return S_OK;
}

HRESULT CSound_Manager::Set_Listener(const _float3&amp; vPos, const _float3&amp; vLook, const _float3&amp; vUp, const _float3&amp; vVelocity) {
// 엔진의 Vector3를 FMOD_VECTOR로 캐스팅
FMOD_VECTOR Position = *reinterpret_cast&lt;const FMOD_VECTOR*&gt;(&amp;vPos);
FMOD_VECTOR Forward = *reinterpret_cast&lt;const FMOD_VECTOR*&gt;(&amp;vLook);
FMOD_VECTOR Up = *reinterpret_cast&lt;const FMOD_VECTOR*&gt;(&amp;vUp);
FMOD_VECTOR Velocity = *reinterpret_cast&lt;const FMOD_VECTOR*&gt;(&amp;vVelocity);

    // 3D 리스너 속성 업데이트
    m_pSystem-&gt;set3DListenerAttributes(0, &amp;Position, &amp;Velocity, &amp;Forward, &amp;Up);
    m_pSystem-&gt;update();

    return S_OK;
}

HRESULT CSound_Manager::Pause_Group(const SOUNDGROUP&amp; eGroup) {
if (m_SoundGroups[eGroup].pGroup) {
m_SoundGroups[eGroup].pGroup-&gt;setPaused(true);
}

    return S_OK;
}

HRESULT CSound_Manager::Resume_Group(const SOUNDGROUP&amp; eGroup) {
if (m_SoundGroups[eGroup].pGroup) {
m_SoundGroups[eGroup].pGroup-&gt;setPaused(false);
}

    return S_OK;
}

HRESULT CSound_Manager::Mute_Group(const SOUNDGROUP&amp; eGroup, const _bool&amp; isMuted) {
m_SoundGroups[eGroup].isMuted = isMuted;
if (m_SoundGroups[eGroup].pGroup) {
m_SoundGroups[eGroup].pGroup-&gt;setMute(isMuted);
}

    return S_OK;
}

HRESULT CSound_Manager::Set_Group_Volume(const SOUNDGROUP&amp; eGroup, const _float&amp; fVolume) {
m_SoundGroups[eGroup].fVolume = fVolume;
if (m_SoundGroups[eGroup].pGroup) {
m_SoundGroups[eGroup].pGroup-&gt;setVolume(fVolume);
}

    return S_OK;
}

HRESULT CSound_Manager::Set_Pitch(const SOUNDGROUP&amp; eGroup, const _float&amp; fPitch) {
if (m_SoundGroups[eGroup].pGroup) { m_SoundGroups[eGroup].pGroup-&gt;setPitch(fPitch); }

    return S_OK;
}

CSound_Manager* CSound_Manager::Create() {
CSound_Manager* pInstance = new CSound_Manager();

    if (FAILED(pInstance-&gt;Initialize_Sound_Manager())) {
        MSG_BOX(&quot;Failed to Create : CSound_Manager&quot;);
        Safe_Release(pInstance);
    }

    return pInstance;
}

void CSound_Manager::Free() {
m_PlayingSounds.clear();

    for (auto&amp; MyPair : m_Sounds) {
        if (MyPair.second) {
            MyPair.second-&gt;release();
            MyPair.second = nullptr;
        }
    }
    m_Sounds.clear();

    m_pSystem-&gt;release();
}

HRESULT CSound_Manager::Initialize_Sound_Manager() {
System_Create(&amp;m_pSystem, FMOD_VERSION);
m_pSystem-&gt;init(512, FMOD_INIT_NORMAL, NULL);

    // 그룹 생성 (Master, BGM, SFX, Voice 등)
    m_pSystem-&gt;createChannelGroup(&quot;Master&quot;, &amp;m_SoundGroups[MASTER].pGroup);

    m_pSystem-&gt;createChannelGroup(&quot;BGM&quot;, &amp;m_SoundGroups[BGM].pGroup);
    m_pSystem-&gt;createChannelGroup(&quot;Voice&quot;, &amp;m_SoundGroups[VOICE].pGroup);
    m_pSystem-&gt;createChannelGroup(&quot;SFX&quot;, &amp;m_SoundGroups[SFX].pGroup);

    // 효과음 하위 그룹 생성
    m_pSystem-&gt;createChannelGroup(&quot;UI&quot;, &amp;m_SoundGroups[SFX_UI].pGroup);
    m_pSystem-&gt;createChannelGroup(&quot;GAME&quot;, &amp;m_SoundGroups[SFX_GAME].pGroup);
    m_pSystem-&gt;createChannelGroup(&quot;SUBGAME&quot;, &amp;m_SoundGroups[SFX_GAME_SUB].pGroup);

    // 캐릭터별 하위 그룹 생성
    m_pSystem-&gt;createChannelGroup(&quot;SFX_ALPEN&quot;, &amp;m_SoundGroups[SFX_ALPEN].pGroup);
    m_pSystem-&gt;createChannelGroup(&quot;SFX_SHIONNE&quot;, &amp;m_SoundGroups[SFX_SHIONNE].pGroup);
    m_pSystem-&gt;createChannelGroup(&quot;SFX_LINWELL&quot;, &amp;m_SoundGroups[SFX_LINWELL].pGroup);
    m_pSystem-&gt;createChannelGroup(&quot;SFX_LAW&quot;, &amp;m_SoundGroups[SFX_LAW].pGroup);

    // 계층 연결
    m_SoundGroups[SFX_GAME].pGroup-&gt;addGroup(m_SoundGroups[SFX_ALPEN].pGroup);
    m_SoundGroups[SFX_GAME].pGroup-&gt;addGroup(m_SoundGroups[SFX_SHIONNE].pGroup);
    m_SoundGroups[SFX_GAME].pGroup-&gt;addGroup(m_SoundGroups[SFX_LINWELL].pGroup);
    m_SoundGroups[SFX_GAME].pGroup-&gt;addGroup(m_SoundGroups[SFX_LAW].pGroup);

    m_SoundGroups[SFX].pGroup-&gt;addGroup(m_SoundGroups[SFX_UI].pGroup);
    m_SoundGroups[SFX].pGroup-&gt;addGroup(m_SoundGroups[SFX_GAME].pGroup);
    m_SoundGroups[SFX].pGroup-&gt;addGroup(m_SoundGroups[SFX_GAME_SUB].pGroup);

    m_SoundGroups[MASTER].pGroup-&gt;addGroup(m_SoundGroups[BGM].pGroup);
    m_SoundGroups[MASTER].pGroup-&gt;addGroup(m_SoundGroups[VOICE].pGroup);
    m_SoundGroups[MASTER].pGroup-&gt;addGroup(m_SoundGroups[SFX].pGroup);

    return S_OK;
}

Sound* CSound_Manager::Find_Sound(const _tchar* pSoundKey) {
auto iter = m_Sounds.find(pSoundKey);

    if (iter == m_Sounds.end()) {
        return nullptr;
    }

    return iter-&gt;second;
}

void CSound_Manager::Find_SoundGroup(const CHANNELID&amp; eID, _uint&amp; iIndex) {
switch (eID) {
case SOUND_BGM:
iIndex = BGM;
break;

        case SOUND_VOICE:
            iIndex = VOICE;
            break;

        case SOUND_UI:
            iIndex = SFX_UI;
            break;

        case SOUND_GAME:
            iIndex = SFX_GAME;
            break;

        case SOUND_ALPEN:
            iIndex = SFX_ALPEN;
            break;

        case SOUND_SHIONNE:
            iIndex = SFX_SHIONNE;
            break;

        case SOUND_LINWELL:
            iIndex = SFX_LINWELL;
            break;

        case SOUND_LAW:
            iIndex = SFX_LAW;
            break;

        case SOUND_SUBGAME:
            iIndex = SFX_GAME_SUB;
            break;
    }
}
</code></pre>
</details>' WHERE path = '/directx/team/tales_of_arise/' AND html = '' AND version = 1;
INSERT OR IGNORE INTO pages (path, title, source, meta, html, published, sort) VALUES ('/directx/team/wizard_of_legend/', 'Wizard of Legend 모작 (DirectX9)', '---
title: Wizard of Legend 모작 (DirectX9)
menu: Wizard of Legend 모작
thumbnail: /media/thumbnails/wizard_of_legend.webp
subtitle: 쿼터뷰 로그라이크 액션 게임 팀 프로젝트
youtube_id: gHBg1JuK-28
period: 2024.07 (약 1개월)
members: 4인 (한규만[팀장], 이성호, 이세형, 김승태)
role: 스킬 시스템, UI, 최종 보스(Master Sura)
tech: [C++, DirectX9, FMOD, HLSL]
github: https://github.com/Pyke-Lee/SR-Team-Project
---

## 프로젝트 개요

쿼터뷰 로그라이크 액션 게임 Wizard of Legend를 DirectX9로 모작한 팀 프로젝트입니다.
4인이 함께 진행했으며, 자체 제작한 DirectX9 프레임워크(GameObject–Component 구조, 프로토타입 클론 방식) 위에 게임을 구현했습니다.
저는 이 프로젝트에서 **스킬 캐스팅 시스템, 상태창 UI, 최종 보스(Master Sura)**를 담당했습니다.

게임의 핵심 재미는 속성별 마법(불·공기·물·번개·혼돈)을 퀵슬롯에 장착해 조합하는 것이며, 각 스킬은 팀장이 설계한 `CSkill` 기반 구조 위에 실제 동작을 구현하는 방식으로 만들었습니다.

## 스킬 캐스팅 시스템

### 퀵슬롯과 쿨다운 구조

플레이어는 퀵슬롯 5개(좌클릭·스페이스·우클릭·Q·E)에 스킬을 장착합니다.
슬롯에 장착된 스킬은 `SKILL` 열거형 값으로, 슬롯별 쿨다운은 `COOLDOWN` 구조체 배열(`m_tCooldown`)로 관리합니다.
`Key_Input`에서 입력이 들어오면 해당 슬롯의 쿨다운을 확인한 뒤, 장착된 스킬에 맞는 `Cast_*` 함수를 호출합니다.

<details class="code-block">
<summary>Player.h <span class="file-badge">플레이어 클래스 구조</span></summary>

```cpp
#pragma once

#include "Unit.h"
#include "Define.h"
#include "Casting.h"

BEGIN(Engine)

class CCalculator;

END

class CPlayer : public Engine::CUnit {
public:
enum PLAYERHOOD { HOOD_BEGIN = -1, RED, YELLOW, GRAY, HOOD_END };
enum PLAYERMOTION {
MOTION_BEGIN = -1,
IDLE,
RUN,
DASH,
DEAD,
PUNCH,
SLAM,
DANCE,
MOTION_END
};
enum PLAYERDIRECTION {
DIR_BEGIN = -1,
BACK,
FRONT,
LEFT,
RIGHT,
DIR_END
};
enum QUICKSLOT {
SLOT_LB,
SLOT_SPACE,
SLOT_RB,
SLOT_Q,
SLOT_E,
SLOT_END
};

private:
explicit CPlayer(LPDIRECT3DDEVICE9 pGraphicDevice);
virtual ~CPlayer() {}

public:
virtual HRESULT Ready_GameObject();
virtual _int Update_GameObject(const _float& fTimeDelta);
virtual void LateUpdate_GameObject(const _float& fTimeDelta);
virtual void Render_GameObject();

public:
const _bool& Get_Casting() { return m_bCasting; }
const SKILL& Get_QuickSlot(const QUICKSLOT& eSlot) { return m_eQuickSlot[eSlot]; }
Engine::SKILL* Get_pQuickSlot() { return m_eQuickSlot; }
Engine::RELIC* Get_pRelicSlot() { return m_eRelicSlot; }
const PLAYERHOOD& Get_Hood() { return m_eHood; }
const COOLDOWN& Get_Cooldown(QUICKSLOT eSlot) { return m_tCooldown[eSlot]; }
_int Get_Direction() override { return (_int)m_eDirection; }

public:
void Set_QuickSlot(const QUICKSLOT& eSlot, const SKILL& eSkill) { m_eQuickSlot[eSlot] = eSkill; }
void Set_Hood(const PLAYERHOOD& eHood) { m_eHood = eHood; }
void Set_Render(const _bool& isRender) { m_bRender = isRender; }
void Set_Collision(const _bool& bCollision) { m_bCollision = bCollision; }
void Get_Relic(const RELIC& Relic);
void Equip_Relic(const RELIC& Relic);
void Get_Skill(const SKILL& Skill);
void Add_Relic_Stat(const RELIC& Relic);
void Sub_Relic_Stat(const RELIC& Relic);
void Set_Idle();
void Clear_State();
void Set_BackView() {
m_bCamera = true;
m_bFix = true;
}
void Set_QuaterView() {
m_bCamera = false;
m_bFix = false;
}
void Set_Rotation(const _float& fRad);
void Change_Camera();
void Set_Motion(PLAYERMOTION eMotion) { m_eMotion = eMotion; }
void Set_Stun(const _bool& bStun = true);
void Check_Stun(const _float& fTimeDelta);
void Check_Hood();

	void Make_BigTeleport();
	void Make_SmallTeleport();
	const _bool& Is_Teleport() { return m_bTeleport; }
	void Set_FinalBoss_Pos(const _float& fX, const _float& fZ) { m_vFinalBossPos = { fX, 1.5f, fZ }; }
	void Move_FinalBoss_Pos();
	void Set_Direction(PLAYERDIRECTION eDir) { m_eDirection = eDir; }
	void Set_Token(const _bool& bToken) { m_bToken = bToken; }
	const _bool& Get_Token() { return m_bToken; }
	virtual void	Add_Hp() override; 

public:
static CPlayer* Create(LPDIRECT3DDEVICE9 pGraphicDev);

private:
HRESULT Add_Component();
void Key_Input(const _float& fTimeDelta);
void Mouse_Move(const _float& fTimeDelta);
void Mouse_Fix();
void Move_Frame(const _float& fTimeDelta);
void Update_Cooldown(const _float& fTimeDelta);
void Resurrection();

private:
void Cast_Casting();
void Cast_ShockNova();
void Cast_DistortionBeam();
void Cast_NullParade();
void Cast_ChaosAssault();
void Cast_RagingInferno();
void Cast_SnowflakeChakrams();
void Cast_FlameDash();
void Cast_WindSlash();
void Cast_ChaosCrusher();

	void Teleport();
	void Find_EndPoint(_vec3& vEndPoint);

private:
virtual void After_Hit(
const _bool& isCri,
const _int& Damage,
const DAMAGETYPE& damagetype,
const _vec3& vInverseDir) override;

private:
virtual void Free();

private:
Engine::CCalculator* m_pCalculatorCom = nullptr;
Engine::CTexture* m_pTextureCom[PLAYERHOOD::HOOD_END][PLAYERMOTION::MOTION_END][PLAYERDIRECTION::DIR_END];

	FRAME m_tFrame;

	PLAYERHOOD m_eHood = PLAYERHOOD::RED;
	PLAYERHOOD m_ePreHood = PLAYERHOOD::HOOD_END;
	PLAYERMOTION m_eMotion = PLAYERMOTION::RUN;
	PLAYERDIRECTION m_eDirection = PLAYERDIRECTION::BACK;

	_bool m_bToken = false;
	_bool m_bDead = false;
	_bool m_bStun = false;
	_bool m_bDash = false;
	_bool m_bCamera = false;
	_bool m_bFix = false;
	_bool m_bPunch = false;
	_bool m_bSlam = false;
	_bool m_bCasting = false;
	_float m_fSpeed = 16.f;
	_float m_fDashTimer {};
	_float m_fStunTimeSum = 0.f;
	_float m_fStunDuration = 1.5f;
	_bool m_bSuperCarrotCake = false;
	_int m_iSuperCarrotCake = 0;
	_int m_iSuperCarrotCakeMax = 75;

	// Teleport
	_vec3 m_vTargetPos {};
	_vec3 m_vTeleportDir {};
	_float m_fTeleportDistance = 7.f;
	_float m_fTeleportCoolTime = 0.7f;
	_float m_fTeleportTimer = m_fTeleportCoolTime;
	_bool m_bTeleport {};
	_bool m_bMakeSmallTelport {};

	CSkill* m_pCasting = nullptr;

	Engine::SKILL m_eQuickSlot[SLOT_END] = {AIR_WIND_SLASH, SKILL_NONE, SKILL_NONE, SKILL_NONE, SKILL_NONE };
	//Engine::SKILL m_eQuickSlot[SLOT_END] = { CHAOS_CHAOS_CRUSHER, CHAOS_CHAOTIC_RIFT, CHAOS_NULL_PARADE, CHAOS_DISTORTION_BEAM, CHAOS_DEATH_TORNADO };
	COOLDOWN m_tCooldown[SLOT_END] = {};

	//	Gyuman Temp Add
	Engine::RELIC m_eRelicSlot[10] = { MISC_ROXELS_PENDULUM, RELIC_NONE, RELIC_NONE, RELIC_NONE, RELIC_NONE,
									  RELIC_NONE, RELIC_NONE, RELIC_NONE, RELIC_NONE, RELIC_NONE };
	_int m_iRelicCount = 1;

	_bool m_bRender = true;

	_vec3 m_vFinalBossPos { 0.f, 0.f, 0.f };
};
```

</details>

`Key_Input`은 이동(WASD)·대시(스페이스)·공격(마우스/Q/E) 입력을 처리합니다.
공격 입력마다 해당 슬롯의 쿨다운이 남아 있는지 먼저 검사하고, 쿨다운이 끝났을 때만 장착된 스킬에 맞는 `Cast_*` 함수를 호출합니다.
대시 중에는 삼각함수(`cosf`) 기반 감속 곡선으로 이동을 처리합니다.

<details class="code-block">
<summary>Player.cpp — Key_Input <span class="file-badge">입력·쿨다운·캐스팅 분기</span></summary>

```cpp
void CPlayer::Key_Input(const _float &fTimeDelta)
{
	// INFO UI 온 오프
	if (Engine::Get_DIKeyDown(DIK_TAB) && (!Engine::Is_ActiveUI() || Engine::Get_Render(CUIMgr::UI_ID::INFO)))
	{
		CSoundMgr::GetInstance()->PlaySound(L"Player/PaperFlap3.wav", SOUND_EFFECT, 0.8f); // 플레이어 정보창 사운드
		if (Engine::Get_Render(CUIMgr::UI_ID::INFO))
		{
			Engine::InActive_UI(CUIMgr::UI_ID::INFO);
		}
		else
		{
			Engine::Active_UI(CUIMgr::UI_ID::INFO);
		}
	}

	if (Engine::Get_DIKeyDown(DIK_ESCAPE) && Engine::Get_Render(CUIMgr::UI_ID::INFO))
	{
		CSoundMgr::GetInstance()->PlaySound(L"Player/PaperFlap3.wav", SOUND_EFFECT, 0.8f); // ESC 키 사운드
		Engine::InActive_UI(CUIMgr::UI_ID::INFO);
	}
		

	if (CUIMgr::GetInstance()->Is_ActiveUI())
	{
		return;
	}

	_vec3 vDirX{0.f, 0.f, 0.f}, vDirZ{0.f, 0.f, 0.f};

	m_pTransformCom->Get_Info(INFO_LOOK, &vDirZ);
	m_pTransformCom->Get_Info(INFO_RIGHT, &vDirX);
	VEC3NORMAL(&vDirX);
	VEC3NORMAL(&vDirZ);

	if (!m_bDead && !m_bDash && !m_bPunch && !m_bSlam && !m_bStun)
	{
		if (Engine::Get_DIKeyState(DIK_W) & 0x80)
		{
			m_pTransformCom->Move_Pos(&vDirZ, fTimeDelta, m_fSpeed);
			if (m_eDirection != PLAYERDIRECTION::BACK || m_eMotion != PLAYERMOTION::RUN)
			{
				m_eMotion = PLAYERMOTION::RUN;
				m_eDirection = PLAYERDIRECTION::BACK;
				m_tFrame.iFrameStart = 0;
				m_tFrame.iFrameEnd = 5;
				m_tFrame.fChangeSec = 0.1f;
				m_tFrame.fTimeSum = 0.f;
				//CSoundMgr::GetInstance()->PlaySound(L"Player/PlayerFootstep.wav", SOUND_EFFECT, 0.6f); // 걷기 사운드
			}
		}
		else if (Engine::Get_DIKeyState(DIK_S) & 0x80)
		{
			m_pTransformCom->Move_Pos(&vDirZ, fTimeDelta, -m_fSpeed);
			if (m_eDirection != PLAYERDIRECTION::FRONT || m_eMotion != PLAYERMOTION::RUN)
			{
				m_eMotion = PLAYERMOTION::RUN;
				m_eDirection = PLAYERDIRECTION::FRONT;
				m_tFrame.iFrameStart = 0;
				m_tFrame.iFrameEnd = 5;
				m_tFrame.fChangeSec = 0.1f;
				m_tFrame.fTimeSum = 0.f;
				//CSoundMgr::GetInstance()->PlaySound(L"Player/PlayerFootstep.wav", SOUND_EFFECT, 0.6f); // 걷기 사운드
			}
		}
		else if (Engine::Get_DIKeyState(DIK_A) & 0x80)
		{
			m_pTransformCom->Move_Pos(&vDirX, fTimeDelta, -m_fSpeed);
			if (m_eDirection != PLAYERDIRECTION::LEFT || m_eMotion != PLAYERMOTION::RUN)
			{
				m_eMotion = PLAYERMOTION::RUN;
				m_eDirection = PLAYERDIRECTION::LEFT;
				m_tFrame.iFrameStart = 0;
				m_tFrame.iFrameEnd = 3;
				m_tFrame.fChangeSec = 0.1f;
				m_tFrame.fTimeSum = 0.f;
				//CSoundMgr::GetInstance()->PlaySound(L"Player/PlayerFootstep.wav", SOUND_EFFECT, 0.6f); // 걷기 사운드
			}
		}
		else if (Engine::Get_DIKeyState(DIK_D) & 0x80)
		{
			m_pTransformCom->Move_Pos(&vDirX, fTimeDelta, m_fSpeed);
			if (m_eDirection != PLAYERDIRECTION::RIGHT || m_eMotion != PLAYERMOTION::RUN)
			{
				m_eMotion = PLAYERMOTION::RUN;
				m_eDirection = PLAYERDIRECTION::RIGHT;
				m_tFrame.iFrameStart = 0;
				m_tFrame.iFrameEnd = 3;
				m_tFrame.fChangeSec = 0.1f;
				m_tFrame.fTimeSum = 0.f;
				//CSoundMgr::GetInstance()->PlaySound(L"Player/PlayerFootstep.wav", SOUND_EFFECT, 0.6f); // 걷기 사운드
			}
		}
		else
		{
			m_eMotion = PLAYERMOTION::IDLE;
			m_tFrame.iFrameStart = 0;
			m_tFrame.iFrameEnd = 0;
			m_tFrame.fChangeSec = 0.f;
			m_tFrame.fTimeSum = 0.f;
		}

		if (!m_bDead)
		{
			if (Engine::Get_DIKeyDown(DIK_SPACE))
			{
				if (m_bDash || (m_eQuickSlot[SLOT_SPACE] == CHAOS_CHAOTIC_RIFT && m_fTeleportTimer < m_fTeleportCoolTime))
				{
					return;
				}

				m_fDashTimer = 0.f;
				m_fTeleportTimer = 0.f;
				m_bDash = true;
				m_eMotion = PLAYERMOTION::DASH;
				m_tFrame.iFrameStart = 0;

				if (m_eQuickSlot[SLOT_SPACE] == SKILL_NONE || ((m_eQuickSlot[SLOT_SPACE] == CHAOS_CHAOTIC_RIFT || m_eQuickSlot[SLOT_SPACE] == FIRE_FLAME_DASH) && m_tCooldown[SLOT_SPACE].fCooldown > m_tCooldown[SLOT_SPACE].fTimeSum)) {
					CSoundMgr::GetInstance()->PlaySound(L"Player/StandardDash.wav", SOUND_EFFECT, 0.7f); // 대쉬 키 사운드
				}

				if (m_eDirection == PLAYERDIRECTION::BACK)
				{
					m_tFrame.iFrameEnd = 2;
				}
				else if (m_eDirection == PLAYERDIRECTION::FRONT)
				{
					m_tFrame.iFrameEnd = 3;
				}
				else if (m_eDirection == PLAYERDIRECTION::LEFT || m_eDirection == PLAYERDIRECTION::RIGHT)
				{
					m_tFrame.iFrameEnd = 5;
				}
				m_tFrame.fChangeSec = 0.2f;
				m_tFrame.fTimeSum = 0.f;

				switch (m_eQuickSlot[SLOT_SPACE]) {
				case FIRE_FLAME_DASH:
					Cast_FlameDash();
					break;

				case CHAOS_CHAOTIC_RIFT:
					Make_BigTeleport();
					break;
				}
			}

			if (Engine::Get_DIMouseDown(DIM_LB))
			{
				if (!m_bPunch)
				{
					m_eMotion = PLAYERMOTION::PUNCH;
					m_tFrame.iFrameStart = 0;
					m_tFrame.iFrameEnd = 1;
					m_tFrame.fChangeSec = 0.15f;
					m_tFrame.fTimeSum = 0.f;
					m_bPunch = true;

					if (m_tCooldown[SLOT_LB].fCooldown > m_tCooldown[SLOT_LB].fTimeSum)
					{
						return;
					}

					if (m_bCamera)
					{
						m_eDirection = PLAYERDIRECTION::BACK;
					}

					switch (m_eQuickSlot[SLOT_LB])
					{
					case AIR_WIND_SLASH:
						CSoundMgr::GetInstance()->PlaySound(L"Player/StandardSpinSingle.wav", SOUND_EFFECT, 0.8f);
						Cast_WindSlash();
						break;

					case CHAOS_CHAOS_CRUSHER:
						CSoundMgr::GetInstance()->PlaySound(L"Skill/Chaos/ChaosBeamStart.wav", SOUND_EFFECT, 0.8f);
						Cast_ChaosCrusher();
						break;
					}
				}
			}

			if (Engine::Get_DIMouseDown(DIM_RB))
			{
				if (m_tCooldown[SLOT_RB].fCooldown > m_tCooldown[SLOT_RB].fTimeSum)
				{
					return;
				}

				switch (m_eQuickSlot[SLOT_RB])
				{
				case FIRE_RAGING_INFERNO:
					CSoundMgr::GetInstance()->PlaySound(L"Skill/Fire/FlameSpinUp.wav", SOUND_EFFECT, 0.8f);
					Cast_RagingInferno();
					break;

				case CHAOS_NULL_PARADE:
					Cast_NullParade();
					break;
				}
			}

			if (Engine::Get_DIKeyState(DIK_Q))
			{
				if (m_tCooldown[SLOT_Q].fCooldown > m_tCooldown[SLOT_Q].fTimeSum)
				{
					return;
				}

				switch (m_eQuickSlot[SLOT_Q])
				{
				case LIGHTNING_SHOCK_NOVA:
					Cast_Casting();
					break;

				case CHAOS_DISTORTION_BEAM:
					Cast_DistortionBeam();
					break;
				}
			}

			if (Engine::Get_DIKeyDown(DIK_E))
			{
				if (m_tCooldown[SLOT_E].fCooldown > m_tCooldown[SLOT_E].fTimeSum)
				{
					return;
				}

				switch (m_eQuickSlot[SLOT_E])
				{
				case WATER_SNOWFLAKE_CHAKRAMS:
					CSoundMgr::GetInstance()->PlaySound(L"Skill/waterSnowLake.wav", SOUND_EFFECT, 0.8f);
					Cast_SnowflakeChakrams();
					break;

				case CHAOS_DEATH_TORNADO:
					CSoundMgr::GetInstance()->PlaySound(L"Skill/Chaos/waterSnowLake.wav", SOUND_EFFECT, 0.8f);
					Cast_ChaosAssault();
					break;
				}
			}

			if (Engine::Get_DIKeyDown(DIK_F5))
			{
				Change_Camera();
			}
		}
	}
	
	if (!m_bDead && !m_bDash && !m_bPunch && !m_bStun) {
		if (Engine::Get_DIKeyState(DIK_Q)) {
			if (m_tCooldown[SLOT_Q].fCooldown > m_tCooldown[SLOT_Q].fTimeSum) {
				return;
			}

			switch (m_eQuickSlot[SLOT_Q]) {
			case LIGHTNING_SHOCK_NOVA:
				Cast_Casting();
				break;

			case CHAOS_DISTORTION_BEAM:
				Cast_DistortionBeam();
				break;
			}
		}
	}

	if (m_bDash)
	{
		_vec3 vLook{};
		_matrix matRotation{};
		m_pTransformCom->Get_Info(INFO::INFO_LOOK, &vLook);
		vLook.y = 0.f;
		D3DXVec3Normalize(&vLook, &vLook);

		switch (m_eDirection)
		{
		case PLAYERDIRECTION::LEFT:
			D3DXMatrixRotationY(&matRotation, D3DXToRadian(270.f));
			D3DXVec3TransformNormal(&vLook, &vLook, &matRotation);
			m_fDashTimer += fTimeDelta;
			m_pTransformCom->Move_Pos(&vLook, 0.1f, 4.5f * cosf(D3DXToRadian(190.f * m_fDashTimer)));
			break;
		case PLAYERDIRECTION::RIGHT:
			D3DXMatrixRotationY(&matRotation, D3DXToRadian(90.f));
			D3DXVec3TransformNormal(&vLook, &vLook, &matRotation);
			m_fDashTimer += fTimeDelta;
			m_pTransformCom->Move_Pos(&vLook, 0.1f, 4.5f * cosf(D3DXToRadian(190.f * m_fDashTimer)));
			break;
		case PLAYERDIRECTION::BACK:
			m_fDashTimer += fTimeDelta;
			m_pTransformCom->Move_Pos(&vLook, 0.1f, 4.5f * cosf(D3DXToRadian(190.f * m_fDashTimer)));
			break;
		case PLAYERDIRECTION::FRONT:
			D3DXMatrixRotationY(&matRotation, D3DXToRadian(180.f));
			D3DXVec3TransformNormal(&vLook, &vLook, &matRotation);
			m_fDashTimer += fTimeDelta;
			m_pTransformCom->Move_Pos(&vLook, 0.1f, 4.5f * cosf(D3DXToRadian(190.f * m_fDashTimer)));
			break;
		}

		// Check Over TargetPos
		_vec3 vPlayerPos{};
		m_pTransformCom->Get_Info(INFO_POS, &vPlayerPos);
		if (m_bTeleport)
		{
			if (D3DXVec3Dot(&vLook, &(vPlayerPos - m_vTargetPos)) > 0.f)
				m_pTransformCom->Set_Pos(m_vTargetPos);
		}

		if (m_bTeleport)
			Make_SmallTeleport();
	}

#pragma region DEBUG KEY
if (Engine::Get_DIKeyDown(DIK_F1)) { if (m_bDead) { Resurrection(); } } // 부활
else if (Engine::Get_DIKeyDown(DIK_F2)) { m_iHp = m_iMaxHp; } // 체력 100% 회복
else if (Engine::Get_DIKeyDown(DIK_F3)) { m_iMana = m_iMaxMana; } // 마나 100% 회복
#ifdef _DEBUG
else if (Engine::Get_DIKeyDown(DIK_F4)) { m_iMoney += 1000; } // 골드 1000 획득
else if (Engine::Get_DIKeyDown(DIK_F8)) { _vec3 vPos { 0.f, 0.f, 0.f }; m_pTransformCom->Get_Info(INFO::INFO_POS, &vPos); cout << vPos.x << " " << vPos.y << " " << vPos.z << endl; } // 콘솔에 위치 정보 출력
#endif
#pragma endregion
}
```

</details>

`Update_Cooldown`은 매 프레임 모든 슬롯의 쿨다운 타이머를 누적합니다.
`Cast_ShockNova`는 마나를 소모하는 강화 캐스팅으로, 마나가 가득 찼을 때(`m_iMana == m_iMaxMana`)는 상하좌우 4방향에, 그렇지 않으면 중앙 한 곳에만 스킬을 생성합니다.
스킬을 생성한 뒤에는 해당 스킬의 쿨다운 값을 슬롯에 설정합니다.

<details class="code-block">
<summary>Player.cpp — Update_Cooldown / Cast_ShockNova <span class="file-badge">쿨다운 갱신·마나 소모 캐스팅</span></summary>

```cpp
void CPlayer::Update_Cooldown(const _float &fTimeDelta)
{
	for (_uint i = 0; i < SLOT_END; ++i)
	{
		if (m_tCooldown[i].fCooldown > m_tCooldown[i].fTimeSum)
		{
			m_tCooldown[i].fTimeSum += fTimeDelta;
		}
		if (m_tCooldown[i].fCooldown < m_tCooldown[i].fTimeSum)
		{
			m_tCooldown[i].fCooldown = m_tCooldown[i].fTimeSum;
		}
	}
}

void CPlayer::Cast_ShockNova()
{
if (m_tCooldown[SLOT_Q].fCooldown > m_tCooldown[SLOT_Q].fTimeSum)
{
return;
}

	CSkill *pSkill = nullptr;

	if (m_iMana == m_iMaxMana)
	{
		m_iMana = 0;

		pSkill = CShockNova::Create(m_pGraphicDev);
		NULL_CHECK_RETURN(pSkill, );
		dynamic_cast<CShockNova *>(pSkill)->Set_Direction(CShockNova::LEFT);
		Engine::Add_PlayerSkill(pSkill);

		pSkill = CShockNova::Create(m_pGraphicDev);
		NULL_CHECK_RETURN(pSkill, );
		dynamic_cast<CShockNova *>(pSkill)->Set_Direction(CShockNova::RIGHT);
		Engine::Add_PlayerSkill(pSkill);

		pSkill = CShockNova::Create(m_pGraphicDev);
		NULL_CHECK_RETURN(pSkill, );
		dynamic_cast<CShockNova *>(pSkill)->Set_Direction(CShockNova::UP);
		Engine::Add_PlayerSkill(pSkill);

		pSkill = CShockNova::Create(m_pGraphicDev);
		NULL_CHECK_RETURN(pSkill, );
		dynamic_cast<CShockNova *>(pSkill)->Set_Direction(CShockNova::DOWN);
		Engine::Add_PlayerSkill(pSkill);
	}
	else
	{
		pSkill = CShockNova::Create(m_pGraphicDev);
		NULL_CHECK_RETURN(pSkill, );
		dynamic_cast<CShockNova *>(pSkill)->Set_Direction(CShockNova::CENTER);
		Engine::Add_PlayerSkill(pSkill);
	}

	m_tCooldown[SLOT_Q] = {pSkill->Get_CoolDown(), 0.f};
}
```

</details>

## 속성별 스킬 구현

`CSkill` 기반 클래스의 구조와 프레임은 팀장이 설계했고, 저는 그 위에서 각 속성 스킬의 실제 동작(생성·방향·프레임·충돌)을 구현했습니다.

### ShockNova (번개)

번개 속성 스킬로, `Set_Direction`으로 플레이어 기준 상하좌우 또는 중앙에 노바를 배치합니다.
플레이어의 Look·Right 벡터를 정규화해 방향별 위치를 계산하고, 원형 충돌체(`Set_Default_Circle`)를 설정합니다.
`Move_Frame`으로 스프라이트 프레임을 진행하고, 마지막 프레임에 도달하면 스스로 소멸합니다.

<details class="code-block">
<summary>ShockNova.cpp <span class="file-badge">번개 노바 스킬</span></summary>

```cpp
#include "stdafx.h"
#include "ShockNova.h"
#include "Export_System.h"
#include "Export_Utility.h"
#include "Player.h"
#include "SoundMgr.h"

CShockNova::CShockNova(LPDIRECT3DDEVICE9 pGraphicDevice) : Engine::CSkill(pGraphicDevice) {
}

HRESULT CShockNova::Ready_GameObject() {
FAILED_CHECK_RETURN(Add_Component(), E_FAIL);
m_pTransformCom->Set_Scale(8.f, 8.f, 8.f);
m_pTransformCom->Set_Rotation(ROT_X, D3DXToRadian(90.f));
m_tFrame.iFrameStart = 0;
m_tFrame.iFrameEnd = 7;
m_tFrame.fChangeSec = 0.1f;
m_tFrame.fTimeSum = 0.f;
m_bCollision = true;

	m_fCooldown = 8.f;

	// ������ �Ը� �ۼ�
	m_pTransformCom->Update_Component(0.f);
	m_pCollider->Set_Default_Circle(m_pTransformCom, 7.5f);
	m_eSkillType = LIGHTNING_SHOCK_NOVA;
	m_fAttackDelay = 1.f;

	CSoundMgr::GetInstance()->PlaySound(L"Skill/Light/LightningBurst.wav", SOUND_EFFECT, 0.8f);

	return S_OK;
}

_int CShockNova::Update_GameObject(const _float& fTimeDelta) {
Move_Frame(fTimeDelta);

	if (m_bDead) { CSoundMgr::GetInstance()->StopSound(SOUND_EFFECT); return OBJ_DEAD; }

	return Engine::CSkill::Update_GameObject(fTimeDelta);
}

void CShockNova::LateUpdate_GameObject(const _float& fTimeDelta) {
Engine::CSkill::LateUpdate_GameObject(fTimeDelta);
}

void CShockNova::Render_GameObject() {
m_pGraphicDev->SetTransform(D3DTS_WORLD, m_pTransformCom->Get_WorldMatrix());
m_pGraphicDev->SetRenderState(D3DRS_CULLMODE, D3DCULL_NONE);

	m_pTextureCom->Render_Texture(m_tFrame.iFrameStart);
	m_pBufferCom->Render_Buffer();

	m_pGraphicDev->SetRenderState(D3DRS_CULLMODE, D3DCULL_CCW);
}

void CShockNova::Set_Direction(SkillDir eDir) {
CTransform* pPlayerTransform = dynamic_cast<CTransform*>(Engine::Get_Component(ID_DYNAMIC, L"GameLogic", L"Player", L"Com_Transform"));
_vec3 vPos { 0.f, 0.f, 0.f }, vLook { 0.f, 0.f, 0.f }, vRight { 0.f, 0.f, 0.f };
pPlayerTransform->Get_Info(INFO_POS, &vPos);
pPlayerTransform->Get_Info(INFO_LOOK, &vLook);
pPlayerTransform->Get_Info(INFO_RIGHT, &vRight);
VEC3NORMAL(&vLook);
VEC3NORMAL(&vRight);

	switch (eDir) {
		case SkillDir::LEFT:
			vPos -= vRight * 6.f;
			break;

		case SkillDir::RIGHT:
			vPos += vRight * 6.f;
			break;

		case SkillDir::UP:
			vPos += vLook * 6.f;
			break;

		case SkillDir::DOWN:
			vPos -= vLook * 6.f;
			break;
	}

	m_pTransformCom->Set_Pos(vPos.x, 0.1f, vPos.z);
}

void CShockNova::Set_Pos(CTransform* pTransform) {
_vec3 vPos { 0.f, 0.f, 0.f };
pTransform->Get_Info(INFO_POS, &vPos);

	m_pTransformCom->Set_Pos(vPos.x, 0.1f, vPos.z);
}

void CShockNova::Attack_Routine(CUnit* Target)
{
//_vec3 vPlayerPos{}, vTargetPos{};
//CTransform* pPlayerTransform = Engine::Get_Player()->Get_Transform_Component();
//pPlayerTransform->Get_Info(INFO_POS, &vPlayerPos);
//Target->Get_Transform_Component()->Get_Info(INFO_POS, &vTargetPos);

	//vPlayerPos.y = 0.f;
	//vTargetPos.y = 0.f;

	//static_cast<CPlayer*>(Engine::Get_Player())->Add_Mana(5);

	//_vec3 vCenterPos{};
	//m_pTransformCom->Get_Info(INFO_POS, &vCenterPos);
	//Target->Take_Attack(5, 0.1f, vTargetPos - vPlayerPos, 1, 0.5f, vCenterPos, PROPERTY::LIGHTNING);
}

CShockNova* CShockNova::Create(LPDIRECT3DDEVICE9 pGraphicDevice) {
CShockNova* pInstance = new CShockNova(pGraphicDevice);

	if (FAILED(pInstance->Ready_GameObject())) {
		MSG_BOX("ShockNova Create Failed");
		Engine::Safe_Release(pInstance);
	}

	return pInstance;
}

HRESULT CShockNova::Add_Component() {
CComponent* pComponent = nullptr;

	pComponent = m_pBufferCom = dynamic_cast<CRcTex*>(Engine::Clone_Proto(L"Proto_RcTex"));
	NULL_CHECK_RETURN(pComponent, E_FAIL);
	m_mapComponent[ID_STATIC].insert({ L"Com_Buffer", pComponent });

	pComponent = m_pTransformCom = dynamic_cast<CTransform*>(Engine::Clone_Proto(L"Proto_Transform"));
	NULL_CHECK_RETURN(pComponent, E_FAIL);
	m_mapComponent[ID_DYNAMIC].insert({ L"Com_Transform", pComponent });

	pComponent = m_pTextureCom = dynamic_cast<CTexture*>(Engine::Clone_Proto(L"Proto_Skill_ShockNova"));
	NULL_CHECK_RETURN(pComponent, E_FAIL);
	m_mapComponent[ID_STATIC].insert({ L"Com_Texture", pComponent });

	pComponent = m_pCollider = dynamic_cast<CCollider*>(Engine::Clone_Proto(L"Proto_Collider"));
	NULL_CHECK_RETURN(pComponent, E_FAIL);
	m_mapComponent[ID_STATIC].insert({ L"Com_Collider", pComponent });

	return S_OK;
}

void CShockNova::Move_Frame(const _float& fTimeDelta) {
if (m_tFrame.fChangeSec < m_tFrame.fTimeSum && m_tFrame.fChangeSec != 0.f) {
++m_tFrame.iFrameStart;
m_tFrame.fTimeSum = 0.f;
}
else { m_tFrame.fTimeSum += fTimeDelta; }

	if (m_tFrame.iFrameStart > m_tFrame.iFrameEnd) { m_bDead = true; }
}

void CShockNova::Free() {
Engine::CSkill::Free();
}
```

</details>

### WindSlash (공기)

기본 근접 공격으로 쓰이는 공기 속성 참격입니다.
`Set_Direction`에서 플레이어가 바라보는 각도(`fAngle`)에 방향별 오프셋을 더해 참격을 회전시키고, 좌우 텍스처 중 하나를 무작위로 골라(`m_bRight`) 좌우 스윙을 표현합니다.
사각 충돌체(`Set_Default_Square`)를 사용하며, 충돌 횟수가 일정 수(4)에 도달하면 충돌을 꺼서 다단 히트를 제한합니다.

<details class="code-block">
<summary>WindSlash.cpp <span class="file-badge">공기 참격 스킬</span></summary>

```cpp
#include "stdafx.h"
#include "WindSlash.h"
#include "Export_System.h"
#include "Export_Utility.h"
#include "Player.h"

CWindSlash::CWindSlash(LPDIRECT3DDEVICE9 pGraphicDevice) : Engine::CSkill(pGraphicDevice) {
}

HRESULT CWindSlash::Ready_GameObject() {
FAILED_CHECK_RETURN(Add_Component(), E_FAIL);
m_pTransformCom->Set_Scale(2.f, 2.f, 1.f);
m_pTransformCom->Set_Rotation(ROT_X, D3DXToRadian(90.f));
m_tFrame.iFrameStart = 0;
m_tFrame.iFrameEnd = 6;
m_tFrame.fChangeSec = 0.1f;
m_tFrame.fTimeSum = 0.f;
m_bCollision = true;
m_fCooldown = 0.3f;
m_eSkillType = AIR_WIND_SLASH;

	// ������ �Ը� �ۼ�
	m_pTransformCom->Update_Component(0.f);
	m_pCollider->Set_Default_Square(m_pTransformCom, 3.0f, 3.0f);

	// ��ų ������ ����
	m_fAttackDelay = 5.f;

	return S_OK;
}

_int CWindSlash::Update_GameObject(const _float& fTimeDelta) {
Move_Frame(fTimeDelta);

	if (m_bDead) { return OBJ_DEAD; }

	if (m_pCollider->Get_Collision_Count() == 4)
		m_bCollision = false;

	return Engine::CSkill::Update_GameObject(fTimeDelta);
}

void CWindSlash::LateUpdate_GameObject(const _float& fTimeDelta) {
Engine::CSkill::LateUpdate_GameObject(fTimeDelta);
}

void CWindSlash::Render_GameObject() {
m_pGraphicDev->SetTransform(D3DTS_WORLD, m_pTransformCom->Get_WorldMatrix());
m_pGraphicDev->SetRenderState(D3DRS_CULLMODE, D3DCULL_NONE);

	//m_pGraphicDev->SetTextureStageState(0, D3DTSS_ALPHAOP, D3DTOP_MODULATE);
	//m_pGraphicDev->SetTextureStageState(0, D3DTSS_ALPHAARG1, D3DTA_TEXTURE);
	//m_pGraphicDev->SetTextureStageState(0, D3DTSS_ALPHAARG2, D3DTA_TFACTOR);
	//m_pGraphicDev->SetRenderState(D3DRS_TEXTUREFACTOR, D3DCOLOR_ARGB(100, 255, 255, 255));
	m_pTextureCom[(_int)(m_bRight)]->Render_Texture(m_tFrame.iFrameStart);
	m_pBufferCom->Render_Buffer();
	//m_pGraphicDev->SetTextureStageState(0, D3DTSS_ALPHAOP, D3DTOP_SELECTARG1);

	m_pGraphicDev->SetRenderState(D3DRS_CULLMODE, D3DCULL_CCW);
}

void CWindSlash::Set_Direction(SkillDir eDir, const _float& fAngle) {
CTransform* pPlayerTransform = dynamic_cast<CTransform*>(Engine::Get_Component(ID_DYNAMIC, L"GameLogic", L"Player", L"Com_Transform"));
_vec3 vPos { 0.f, 0.f, 0.f }, vLook { 0.f, 0.f, 0.f }, vRight { 0.f, 0.f, 0.f };
pPlayerTransform->Get_Info(INFO_POS, &vPos);
pPlayerTransform->Get_Info(INFO_LOOK, &vLook);
pPlayerTransform->Get_Info(INFO_RIGHT, &vRight);
VEC3NORMAL(&vLook);
VEC3NORMAL(&vRight);

	switch (eDir) {
		case SkillDir::LEFT:
			m_pTransformCom->Rotation(ROT_Y, (fAngle + D3DXToRadian(270.f)));
			vPos -= vRight * 1.5f;
			break;

		case SkillDir::RIGHT:
			m_pTransformCom->Rotation(ROT_Y, (fAngle + D3DXToRadian(90.f)));
			vPos += vRight * 1.5f;
			break;

		case SkillDir::UP:
			m_pTransformCom->Rotation(ROT_Y, (fAngle + D3DXToRadian(0.f)));
			vPos += vLook * 1.5f;
			break;

		case SkillDir::DOWN:
			m_pTransformCom->Rotation(ROT_Y, (fAngle + D3DXToRadian(180.f)));
			vPos -= vLook * 1.5f;
			break;
	}

	m_pTransformCom->Set_Pos(vPos.x, vPos.y, vPos.z);
	m_pTransformCom->Update_Component(0.f);

	srand((unsigned)time(NULL));
	m_bRight = (_bool)(rand() % 2);
}

void CWindSlash::Attack_Routine(CUnit* Target)
{
// �ش� ���Ͱ� �����̰� �Կ��� �ִ��� üũ
//if (Is_In_DelayList(Target->Get_Tag()))
//	return;

	//_vec3 vSkillUp{};
	//m_pTransformCom->Get_Info(INFO_UP, &vSkillUp);

	//_vec3 vCenterPos{};
	//m_pTransformCom->Get_Info(INFO_POS, &vCenterPos);
	//Target->Take_Attack(5, 0.3f, vSkillUp, 1, 50, vCenterPos, PROPERTY::AIR, 0.5f);
	//static_cast<CPlayer*>(Engine::Get_Player())->Add_Mana();
	//
	//m_DelayList.push_back({ Target->Get_Tag(), 0.f });
}

CWindSlash* CWindSlash::Create(LPDIRECT3DDEVICE9 pGraphicDevice) {
CWindSlash* pInstance = new CWindSlash(pGraphicDevice);

	if (FAILED(pInstance->Ready_GameObject())) {
		MSG_BOX("WindSlash Create Failed");
		Engine::Safe_Release(pInstance);
	}

	return pInstance;
}

HRESULT CWindSlash::Add_Component() {
CComponent* pComponent = nullptr;

	pComponent = m_pBufferCom = dynamic_cast<CRcTex*>(Engine::Clone_Proto(L"Proto_RcTex"));
	NULL_CHECK_RETURN(pComponent, E_FAIL);
	m_mapComponent[ID_STATIC].insert({ L"Com_Buffer", pComponent });

	pComponent = m_pTransformCom = dynamic_cast<CTransform*>(Engine::Clone_Proto(L"Proto_Transform"));
	NULL_CHECK_RETURN(pComponent, E_FAIL);
	m_mapComponent[ID_DYNAMIC].insert({ L"Com_Transform", pComponent });

	pComponent = m_pTextureCom[0] = dynamic_cast<CTexture*>(Engine::Clone_Proto(L"Proto_Skill_WindSlash_Left"));
	NULL_CHECK_RETURN(pComponent, E_FAIL);
	m_mapComponent[ID_STATIC].insert({ L"Com_Texture_Left", pComponent });

	pComponent = m_pTextureCom[1] = dynamic_cast<CTexture*>(Engine::Clone_Proto(L"Proto_Skill_WindSlash_Right"));
	NULL_CHECK_RETURN(pComponent, E_FAIL);
	m_mapComponent[ID_STATIC].insert({ L"Com_Texture_Right", pComponent });

	pComponent = m_pCollider = dynamic_cast<CCollider*>(Engine::Clone_Proto(L"Proto_Collider"));
	NULL_CHECK_RETURN(pComponent, E_FAIL);
	m_mapComponent[ID_STATIC].insert({ L"Com_Collider", pComponent });

	return S_OK;
}

void CWindSlash::Move_Frame(const _float& fTimeDelta) {
if (m_tFrame.fChangeSec < m_tFrame.fTimeSum && m_tFrame.fChangeSec != 0.f) {
++m_tFrame.iFrameStart;
m_tFrame.fTimeSum = 0.f;
}
else { m_tFrame.fTimeSum += fTimeDelta; }

	if (m_tFrame.iFrameStart > m_tFrame.iFrameEnd) { m_bDead = true; }
}

void CWindSlash::Free() {
Engine::CSkill::Free();
}
```

</details>

## UI - 상태창

상태창은 퀵슬롯·스킬 아이콘·쿨다운·체력/마나 게이지·초상화·코인과, 최종 보스전의 보스 체력·보호막 바를 렌더링합니다.

<details class="code-block">
<summary>Status.h <span class="file-badge">상태창 UI 클래스</span></summary>

```cpp
#pragma once
#include "UI.h"

BEGIN(Engine)
class CTestUIBuffer;
class CTransform;
class CTexture;
class CFanBuffer;
END

class CStatus : public CUI
{
private:
explicit CStatus(LPDIRECT3DDEVICE9 pGraphicDev);
virtual ~CStatus() {}

public:
virtual HRESULT			Ready_GameObject();
virtual void			Update_UI(const _float& fTimeDelta) override;
virtual void			Late_Update_UI(const _float& fTimeDelta) override;
virtual void			Render_UI() override;

public:
static CStatus*			Create(LPDIRECT3DDEVICE9 pGraphicDev);

private:
HRESULT					Add_Component();
void					Update_Guage();

private:
virtual void			Free();

private:
// 공통 버퍼
Engine::CTestUIBuffer*	m_pBuffer = nullptr;
Engine::CFanBuffer* m_pFan = nullptr;
// 퀵슬롯
Engine::CTransform*		m_pTransform_QuickSlot = nullptr;
Engine::CTexture*		m_pTexture_QuickSlot = nullptr;
Engine::CTransform*		m_pTransform_Key[5] = {};
Engine::CTexture*		m_pTexture_Key[5] = {};
// 스킬 쿨타임
Engine::CTransform*		m_pTransform_Cooldown[5] = {};
Engine::CTexture*		m_pTexture_Cooldown = nullptr;
// 스킬 아이콘
Engine::CTransform*		m_pTransform_Skill[5] {};
Engine::CTexture*		m_pTexture_Skill = nullptr;
// 게이지 바
Engine::CTransform*		m_pTransform_Gauge[5] {};
Engine::CTexture*		m_pTexture_Gauge[2] {};
// 초상화
Engine::CTransform*		m_pTransform_Portrait = nullptr;
Engine::CTexture*		m_pTexture_Portrait = nullptr;
// 코인
Engine::CTransform*		m_pTransform_Coin[2] {};
Engine::CTexture*		m_pTexture_Coin = nullptr;
// 보스 바
Engine::CTransform*		m_pTransformCom_HpBar[4] {};
Engine::CTexture*		m_pTextureCom_HpBar[4] {};
_float					m_fBackHp = 100.f;
_float					m_fBossBack = 1.f;
};
```

</details>

`Render_UI`는 퀵슬롯에 장착된 스킬을 순회하며 아이콘을 그리고, 슬롯별 쿨다운 비율을 부채꼴 버퍼(`CFanBuffer`)로 시각화합니다.
쿨다운 중에는 남은 시간도 숫자로 표시합니다.
최종 보스전(`SC_BOSS_FINAL`)에서는 보스 체력 바와 함께, 한 박자 늦게 줄어드는 뒷 체력 바(`m_fBossBack`)와 보호막(Shield) 바를 따로 계산해 겹쳐 그립니다.

<details class="code-block">
<summary>Status.cpp — Render_UI <span class="file-badge">퀵슬롯·쿨다운·보스바 렌더</span></summary>

```cpp
void CStatus::Render_UI() {
	if (Engine::Get_Render(CUIMgr::RELIC1) || Engine::Get_Render(CUIMgr::RELIC2) || Engine::Get_Render(CUIMgr::CLOSET))
		return;

	m_pGraphicDev->SetRenderState(D3DRS_CULLMODE, D3DCULL_NONE);

	// 퀵슬롯 렌더링
	m_pGraphicDev->SetTransform(D3DTS_WORLD, m_pTransform_QuickSlot->Get_WorldMatrix());
	m_pTexture_QuickSlot->Render_Texture(0);
	m_pBuffer->Render_Buffer();

	// 스킬 아이콘 렌더링
	Engine::SKILL* pSkill = (static_cast<CPlayer*>(Engine::Get_Player()))->Get_pQuickSlot();

	
	for (int i = 0; i < 5; i++)
	{
		if (pSkill[i] == SKILL_NONE)
			continue;

		m_pGraphicDev->SetTransform(D3DTS_WORLD, m_pTransform_Key[i]->Get_WorldMatrix());
		m_pTexture_Key[i]->Render_Texture(0);
		m_pBuffer->Render_Buffer();

		m_pGraphicDev->SetTransform(D3DTS_WORLD, m_pTransform_Skill[i]->Get_WorldMatrix());
		m_pTexture_Skill->Render_Texture(pSkill[i]);
		m_pBuffer->Render_Buffer();

		COOLDOWN tCooldown = static_cast<CPlayer*>(Engine::Get_Player())->Get_Cooldown((CPlayer::QUICKSLOT)i);

		m_pGraphicDev->SetTransform(D3DTS_WORLD, m_pTransform_Cooldown[i]->Get_WorldMatrix());
		m_pTexture_Cooldown->Render_Texture(0);
		m_pFan->Render_Buffer(1.f - (tCooldown.fTimeSum / tCooldown.fCooldown));

		if (!(Engine::Get_SceneID() == SC_FINAL_ROOM && Engine::Get_PrevSceneID() == SC_FINAL_ROOM && Engine::Get_Render(CUIMgr::FINAL_BOSS)) &&
			!(Engine::Get_SceneID() == SC_BOSS_FINAL && Engine::Get_Render(CUIMgr::FINAL_BOSS)) &&
			!Engine::Get_Render(CUIMgr::GAMECLEAR) && !Engine::Get_Render(CUIMgr::FIRE_BOSS) &&
			!Engine::Get_Render(CUIMgr::ICE_BOSS) &&
			!(Engine::Get_SceneID() == SC_ENDING && Engine::Get_Render(CUIMgr::ENDING_BOSS)) &&
			!(Engine::Get_SceneID() == SC_ENDING && Engine::Is_ActiveUI()) &&
			!Engine::Get_Render(CUIMgr::SKILL_BOOK2) && !Engine::Get_Render(CUIMgr::INFO))
		{
			if (tCooldown.fTimeSum < tCooldown.fCooldown) 
			{
				TCHAR pText[256] = L"";
				swprintf_s(pText, 256, L"%.1f", (tCooldown.fCooldown - tCooldown.fTimeSum));
				Engine::Render_Font_Center(L"Font_SoyaPixel", pText, &_vec2((115.f + (i * 99.f)), 1105.f), D3DXCOLOR(1.f, 1.f, 1.f, 1.f));
			}
		}
	}

	// 체력 게이지
	m_pGraphicDev->SetTransform(D3DTS_WORLD, m_pTransform_Gauge[4]->Get_WorldMatrix());
	m_pTexture_Gauge[1]->Render_Texture(1);
	m_pBuffer->Render_Buffer();

	m_pGraphicDev->SetTransform(D3DTS_WORLD, m_pTransform_Gauge[1]->Get_WorldMatrix());
	m_pTexture_Gauge[1]->Render_Texture(0);
	m_pBuffer->Render_Buffer();

	// 마나 게이지
	m_pGraphicDev->SetTransform(D3DTS_WORLD, m_pTransform_Gauge[2]->Get_WorldMatrix());
	m_pTexture_Gauge[1]->Render_Texture(2);
	m_pBuffer->Render_Buffer();

	// 게이지 렌더링
	m_pGraphicDev->SetTransform(D3DTS_WORLD, m_pTransform_Gauge[0]->Get_WorldMatrix());
	m_pTexture_Gauge[0]->Render_Texture(0);
	m_pBuffer->Render_Buffer();

	// 초상화 렌더링
	m_pGraphicDev->SetTransform(D3DTS_WORLD, m_pTransform_Portrait->Get_WorldMatrix());
	m_pTexture_Portrait->Render_Texture(static_cast<CPlayer*>(Engine::Get_Player())->Get_Hood());
	m_pBuffer->Render_Buffer();

	TCHAR pText[256] = L"";
	CPlayer* pPlayer = static_cast<CPlayer*>(Engine::Get_Player());

	// 체력 텍스트
	if (!Engine::Get_Render(CUIMgr::SKILL_BOOK2) && !Engine::Get_Render(CUIMgr::INFO) && !Engine::Get_Render(CUIMgr::GAMECLEAR) && !(Engine::Get_SceneID() == SC_ENDING && !Engine::Get_Render(CUIMgr::ENDING_BOSS) && Engine::Is_ActiveUI())) {
		swprintf_s(pText, 256, L"%d/%d", pPlayer->Get_CurHealth(), pPlayer->Get_MaxHealth());
		m_pGraphicDev->SetTransform(D3DTS_WORLD, m_pTransform_Gauge[3]->Get_WorldMatrix());
		Engine::Render_Font_Center(L"Font_SoyaPixel", pText, &_vec2(320.f - 2.f, 55.f), D3DXCOLOR(0.f, 0.f, 0.f, 1.f));
		Engine::Render_Font_Center(L"Font_SoyaPixel", pText, &_vec2(320.f + 2.f, 55.f), D3DXCOLOR(0.f, 0.f, 0.f, 1.f));
		Engine::Render_Font_Center(L"Font_SoyaPixel", pText, &_vec2(320.f, 55.f - 2.f), D3DXCOLOR(0.f, 0.f, 0.f, 1.f));
		Engine::Render_Font_Center(L"Font_SoyaPixel", pText, &_vec2(320.f, 55.f + 2.f), D3DXCOLOR(0.f, 0.f, 0.f, 1.f));
		Engine::Render_Font_Center(L"Font_SoyaPixel", pText, &_vec2(320.f, 55.f), D3DXCOLOR(1.f, 1.f, 1.f, 1.f));
	}

	// 코인 렌더링
	m_pGraphicDev->SetTransform(D3DTS_WORLD, m_pTransform_Coin[0]->Get_WorldMatrix());
	m_pTexture_Coin->Render_Texture(0);
	m_pBuffer->Render_Buffer();

	// 코인 텍스트
	if (!Engine::Get_Render(CUIMgr::SKILL_BOOK2) && !Engine::Get_Render(CUIMgr::INFO) && !((Engine::Get_SceneID() == SC_FINAL_ROOM || Engine::Get_SceneID() == SC_BOSS_FINAL) && Engine::Get_Render(CUIMgr::FINAL_BOSS)) && !Engine::Get_Render(CUIMgr::GAMECLEAR) && 
		!Engine::Get_Render(CUIMgr::FIRE_BOSS) && !Engine::Get_Render(CUIMgr::ICE_BOSS) && !(Engine::Get_SceneID() == SC_ENDING && Engine::Get_Render(CUIMgr::ENDING_BOSS)) && !(Engine::Get_SceneID() == SC_ENDING && Engine::Is_ActiveUI())) {
		swprintf_s(pText, 256, L"%d", pPlayer->Get_Money());
		m_pGraphicDev->SetTransform(D3DTS_WORLD, m_pTransform_Coin[1]->Get_WorldMatrix());
		Engine::Render_Font(L"Font_SoyaPixel_Large", pText, &_vec2(420.f - 1.f, 544.f), D3DXCOLOR(0.f, 0.f, 0.f, 1.f));
		Engine::Render_Font(L"Font_SoyaPixel_Large", pText, &_vec2(420.f + 1.f, 544.f), D3DXCOLOR(0.f, 0.f, 0.f, 1.f));
		Engine::Render_Font(L"Font_SoyaPixel_Large", pText, &_vec2(420.f, 544.f - 1.f), D3DXCOLOR(0.f, 0.f, 0.f, 1.f));
		Engine::Render_Font(L"Font_SoyaPixel_Large", pText, &_vec2(420.f, 544.f + 1.f), D3DXCOLOR(0.f, 0.f, 0.f, 1.f));
		Engine::Render_Font(L"Font_SoyaPixel_Large", pText, &_vec2(420.f, 544.f), D3DXCOLOR(1.f, 1.f, 1.f, 1.f));
	}

	// SceneID 와 PrevSceneID가 같으면 씬 이동이 완전히 끝난 상태
	if (Engine::Get_SceneID() == SC_BOSS_FINAL && Engine::Get_PrevSceneID() == SC_BOSS_FINAL) {
		if (static_cast<CFinalBoss*>(Engine::Get_Scene())->Get_Boss()) {
			// HpBar BackGround
			m_pGraphicDev->SetTransform(D3DTS_WORLD, m_pTransformCom_HpBar[0]->Get_WorldMatrix());
			m_pTextureCom_HpBar[0]->Render_Texture(0);
			m_pBuffer->Render_Buffer();

			// Hp Back 비율 계산
			m_pTransformCom_HpBar[3]->Set_Scale((204.f * m_fBossBack), 16.f, 1.f);
			m_pTransformCom_HpBar[3]->Set_Pos((-102.f + (102.f * m_fBossBack)), 248.f, 0.009f);
			m_pTransformCom_HpBar[3]->Update_Component(0.f);

			// Hp Back
			m_pGraphicDev->SetTransform(D3DTS_WORLD, m_pTransformCom_HpBar[3]->Get_WorldMatrix());
			m_pTextureCom_HpBar[3]->Render_Texture(0);
			m_pBuffer->Render_Buffer();

			// Hp Guage 비율 계산
			_float fPercent = static_cast<CFinalBoss*>(Engine::Get_Scene())->Get_Boss()->Get_CurHealth() / (_float)(static_cast<CFinalBoss*>(Engine::Get_Scene())->Get_Boss()->Get_MaxHealth());

			// 비율에 따른 위치값과 가로 길이 설정
			m_pTransformCom_HpBar[1]->Set_Scale((204.f * fPercent), 16.f, 1.f);
			m_pTransformCom_HpBar[1]->Set_Pos((-102.f + (102.f * fPercent)), 248.f, 0.009f);
			m_pTransformCom_HpBar[1]->Update_Component(0.f);

			// Hp Guage
			m_pGraphicDev->SetTransform(D3DTS_WORLD, m_pTransformCom_HpBar[1]->Get_WorldMatrix());
			m_pTextureCom_HpBar[1]->Render_Texture(0);
			m_pBuffer->Render_Buffer();
			
			// Shield Guage 비율 계산
			fPercent = static_cast<CMasterSura*>(static_cast<CFinalBoss*>(Engine::Get_Scene())->Get_Boss())->Get_Shield() / (_float)(static_cast<CMasterSura*>(static_cast<CFinalBoss*>(Engine::Get_Scene())->Get_Boss())->Get_MaxShield());

			if (fPercent > 0.f) {
				// 비율에 따른 위치값과 가로 길이 설정
				m_pTransformCom_HpBar[2]->Set_Scale((204.f * fPercent), 16.f, 1.f);
				m_pTransformCom_HpBar[2]->Set_Pos((-102.f + (102.f * fPercent)), 248.f, 0.009f);
				m_pTransformCom_HpBar[2]->Update_Component(0.f);

				// Shield Guage Render
				m_pGraphicDev->SetTransform(D3DTS_WORLD, m_pTransformCom_HpBar[2]->Get_WorldMatrix());
				m_pTextureCom_HpBar[2]->Render_Texture(0);
				m_pBuffer->Render_Buffer();
			}

			// 몬스터 이름 출력
			m_pGraphicDev->SetTransform(D3DTS_WORLD, m_pTransform_Coin[1]->Get_WorldMatrix());
			Engine::Render_Font_Center(L"Font_Lato", L"마스터 수라", &_vec2(800.f, 60.f), D3DXCOLOR(1.f, 1.f, 1.f, 1.f));
		}
	}

	m_pGraphicDev->SetRenderState(D3DRS_CULLMODE, D3DCULL_CCW);
}
```

</details>

`Update_Guage`는 체력·마나 게이지의 스케일과 위치를 현재 비율에 맞춰 실시간으로 갱신합니다.
플레이어가 피해를 입으면 실제 체력 바는 바로 줄어들지만, 뒷 체력 바(`m_fBackHp`)는 감소 폭에 따라 단계적으로 천천히 따라오게 해 피격 연출을 강조했습니다.
보스 체력 바에도 같은 지연 감소 로직을 적용했습니다.

<details class="code-block">
<summary>Status.cpp — Update_Guage <span class="file-badge">게이지 비율·지연 감소</span></summary>

```cpp
void CStatus::Update_Guage() {
	_vec3 vPos { 0.f, 0.f, 0.f }, vSize { 0.f, 0.f, 0.f };

	_int iMaxHp = static_cast<CPlayer*>(Engine::Get_Player())->Get_MaxHealth();
	_int iCurHp = static_cast<CPlayer*>(Engine::Get_Player())->Get_CurHealth();
	_float fHpPercent = (_float)iCurHp / (_float)iMaxHp;

	m_pTransform_Gauge[1]->Set_Scale((148.f * fHpPercent), 20.f, 0.f);
	vPos = Engine::CPipeline::Calc_PhotoShop_To_Pos((148.f * fHpPercent), 20.f, 79.f, 26.f);
	m_pTransform_Gauge[1]->Set_Pos(vPos.x, vPos.y, 0.089f);

	_float fBackHpPercent = m_fBackHp * 0.01f;

	if (fBackHpPercent > fHpPercent) {
		if (fBackHpPercent - fHpPercent >= 0.05f) {
			if (fBackHpPercent - fHpPercent >= 0.1f) {
				if (fBackHpPercent - fHpPercent >= 0.2f) {
					if (fBackHpPercent - fHpPercent >= 0.4f) {
						m_fBackHp -= 1.f;
					}
					else { m_fBackHp -= 0.8f; }
				}
				else { m_fBackHp -= 0.4f; }
			}
			else { m_fBackHp -= 0.2f; }
		}
		else { m_fBackHp -= 0.1f; }
	}
	else if (fBackHpPercent < fHpPercent) { m_fBackHp = fHpPercent * 100.f; }


	// BossHp
	if (Engine::Get_SceneID() == SC_BOSS_FINAL && Engine::Get_PrevSceneID() == SC_BOSS_FINAL) {
		if (static_cast<CFinalBoss*>(Engine::Get_Scene())->Get_Boss()) {
			_float fPercent = static_cast<CFinalBoss*>(Engine::Get_Scene())->Get_Boss()->Get_CurHealth() / (_float)(static_cast<CFinalBoss*>(Engine::Get_Scene())->Get_Boss()->Get_MaxHealth());

			if (m_fBossBack > fPercent) {
				if (m_fBossBack - fPercent >= 0.05f) {
					if (m_fBossBack - fPercent >= 0.1f) {
						if (m_fBossBack - fPercent >= 0.2f) {
							if (m_fBossBack - fPercent >= 0.4f) { m_fBossBack -= 0.008f; }
							else { m_fBossBack -= 0.004f; }
						}
						else { m_fBossBack -= 0.002f; }
					}
					else { m_fBossBack -= 0.001f; }
				}
				else { m_fBossBack -= 0.0005f; }
			}
			else if (m_fBossBack < fPercent) { m_fBossBack = fPercent; }
		}
	}

	m_pTransform_Gauge[4]->Set_Scale((148.f * fBackHpPercent), 20.f, 0.f);
	vPos = Engine::CPipeline::Calc_PhotoShop_To_Pos((148.f * fBackHpPercent), 20.f, 79.f, 26.f);
	m_pTransform_Gauge[4]->Set_Pos(vPos.x, vPos.y, 0.089f);

	// Mana
	_int iMaxMana = static_cast<CPlayer*>(Engine::Get_Player())->Get_MaxMana();
	_int iCurMana = static_cast<CPlayer*>(Engine::Get_Player())->Get_CurMana();
	_float fManaPercent = (_float)iCurMana / (_float)iMaxMana;

	m_pTransform_Gauge[2]->Set_Scale((117.f * fManaPercent), 10.f, 0.f);
	vPos = Engine::CPipeline::Calc_PhotoShop_To_Pos((117.f * fManaPercent), 10.f, 80.f, 52.f);
	m_pTransform_Gauge[2]->Set_Pos(vPos.x, vPos.y, 0.089f);

	m_pTransform_Gauge[1]->Update_Component(0.f);
	m_pTransform_Gauge[2]->Update_Component(0.f);
	m_pTransform_Gauge[4]->Update_Component(0.f);
}
```

</details>

## 최종 보스 - Master Sura

최종 보스 Master Sura는 골렘을 부리는 0페이즈와 후드를 벗고 직접 싸우는 1페이즈로 나뉩니다.
페이즈마다 패턴 목록을 벡터로 관리하며, 목록을 무작위로 섞은 뒤(`Swap_Phase*_Pattern`) 순서대로 시전합니다.
피격 시 체력보다 보호막(Shield)을 먼저 소모하고, 패턴을 쓸 때마다 체력에 비례해 보호막을 회복(`AddShieldFromHealthPercentage`)해 장기전을 유도합니다.

<details class="code-block">
<summary>MasterSura.h <span class="file-badge">최종 보스 클래스 구조</span></summary>

```cpp
#pragma once
#include "Unit.h"

class CMasterSura : public Engine::CUnit {
public:
enum GOLEMMOTION { GOLEM_BEGIN = -1, GOLEM_IDLE, GOLEM_PILLAR, GOLEM_ORB, GOLEM_COIL, GOLEM_BEAM, GOLEM_BALL, GOLEM_END };
enum HOOD { HOOD_BEGIN = -1, HOOD_ENABLE, HOOD_DISABLE, HOOD_END };
enum MOTION { MOTION_BEGIN = -1, MOTION_IDLE, MOTION_HOOD, MOTION_BOMBING, MOTION_SHOCKNOVA, MOTION_LASER, MOTION_METEOR,
MOTION_UP, MOTION_DOWN, MOTION_LEFT, MOTION_RIGHT, MOTION_SMASH,
MOTION_DASH_UP, MOTION_DASH_DOWN, MOTION_DASH_LEFT, MOTION_DASH_RIGHT,
MOTION_DEAD, MOTION_END };

private:
explicit CMasterSura(LPDIRECT3DDEVICE9 pGraphicDevice);
virtual ~CMasterSura() {}

public:
virtual HRESULT			Ready_GameObject();
virtual _int			Update_GameObject(const _float& fTimeDelta);
virtual void			LateUpdate_GameObject(const _float& fTimeDelta);
virtual void			Render_GameObject();
virtual CTransform*		Get_Transform_Component() { return m_pTransformCom; }

public:
static CMasterSura*		Create(LPDIRECT3DDEVICE9 pGraphicDev);

public:
_int					Get_MaxShield() { return m_iMaxShield; }
_int					Get_Shield() { return m_iShield; }

public:
void					Set_Shield(const _int& iShield) { m_iMaxShield = iShield; m_iShield = iShield; }
void					Add_Shield(const _uint& iShield) { m_iMaxShield += iShield; m_iShield += iShield; }
void					AddShieldFromHealthPercentage(const _float& iPercent) { m_iMaxShield += (_int)(m_iMaxHp * (iPercent * 0.01f)); m_iShield += (_int)(m_iMaxHp * (iPercent * 0.01f)); }
void					Next_Phase();

private:
HRESULT					Add_Component();
HRESULT					Setting_Default();
void					Move_Frame(const _float& fTimeDelta);
void					Change_State();
void					Change_Golem();
void					Move_Golem(const _float& fTimeDelta);
_int					Check_Phase();
void					Phase_Pattern(const _float& fTimeDelta);
void					Check_Smash();
void					Debug_Key();
void					Calc_Distance();
void					Dash(const _float& fTimeDelta);

private:
void					Swap_Phase0_Pattern();
void					Swap_Phase1_Pattern();
void					Pattern_Bombing();
void					Pattern_MortalCoil();
void					Pattern_ShockNova();
void					Pattern_Laser();
void					Pattern_MiniLaser();
void					Pattern_RockSmash();
void					Pattern_Dash();
void					Make_Meteor(const _float& fTimeDelta);

private:
virtual void			Free();
virtual void			After_Hit(const _bool& isCri, const _int& Damage, const DAMAGETYPE& damagetype, const _vec3& vInverseDir);

private:
Engine::CTexture*		m_pTextureCom[HOOD_END][MOTION_END] = {};
Engine::CTexture*		m_pTextureCom_Golem[GOLEM_END] = {};
Engine::CTransform*		m_pTransformCom_Golem = nullptr;

	GOLEMMOTION				m_ePrevGolemMotion = GOLEM_IDLE;
	GOLEMMOTION				m_eGolemMotion = GOLEM_IDLE;
	MOTION					m_ePrevMotion = MOTION_IDLE;
	MOTION					m_eMotion = MOTION_IDLE;
	HOOD					m_eHood = HOOD_DISABLE;

	FRAME					m_tFrame[2] = {};

	_bool					m_bPattern_Golem[GOLEM_END] = {};
	_bool					m_bPattern[MOTION_END] = {};
	_bool					m_bNextPhase = false;
	_bool					m_bPhase0 = false;
	_bool					m_bPhase1 = false;
	_bool					m_bPhase0_UI = false;
	_bool					m_bGolem = true;
	_bool					m_bSmash = false;
	_bool					m_bDash = false;

	_float					m_fDistance = 0.f;
	_float					m_fMakeMeteorTimer = 0.f;

	_int					m_iNowMeteorNumber = 0;
	_int					m_iMaxShield = 0;
	_int					m_iShield = 0;
	_int					m_iCurPhase = 0;
	_int					m_iSmash = 0;
	_int					m_iDashMax = 0;
	_int					m_iDashCnt = 0;

	_vec3					m_vDash = { 0.f, 0.f, 0.f };

	FRAME					m_tPatternFrame = { 0, 0, 0.f, 0.f };

	vector<GOLEMMOTION>		m_vecGolemMotion;
	vector<MOTION>			m_vecMotion;
};
```

</details>

`Update_GameObject`는 매 프레임 페이즈 전환 검사(`Check_Phase`), 골렘 이동, 패턴 진행(`Phase_Pattern`), 대시·강타·메테오 처리를 차례로 호출합니다.
`Check_Phase`는 0페이즈가 끝나면 후드 모션으로, 1페이즈가 끝나면 사망 모션으로 전환합니다.
`Phase_Pattern`은 현재 페이즈에 맞는 골렘 또는 보스 본체의 모션 목록에서 타이머에 맞춰 패턴을 하나씩 꺼내 시전하고, 목록을 다 쓰면 다시 섞습니다.
`Pattern_Bombing`은 페이즈마다 폭격 패턴을 다르게 펼칩니다. 0페이즈에서는 플레이어 방향으로 한 줄, 1페이즈에서는 세 줄을 시간차를 두고 깔아 회피 난이도를 높입니다.

<details class="code-block">
<summary>MasterSura.cpp — Update / Check_Phase / Phase_Pattern / Pattern_Bombing <span class="file-badge">페이즈 전환·패턴 시전</span></summary>

```cpp
_int CMasterSura::Update_GameObject(const _float& fTimeDelta) {
	if (Check_Phase()) { Engine::Active_UI(CUIMgr::GAMECLEAR); return OBJ_DEAD; }

	Engine::Add_RenderGroup(RENDER_ALPHA, this);

	if (m_bGolem) { m_pCollider->Set_Default_Unit(m_pTransformCom, 4.f); }
	else { m_pCollider->Set_Default_Unit(m_pTransformCom, 2.f); }

	m_pTransformCom->Rotation_To_Player();
	m_pTransformCom_Golem->Rotation_To_Player();
	m_pTransformCom->Get_Info(INFO_POS, &m_vPrePosition);

	Move_Golem(fTimeDelta);
	Debug_Key();
	Phase_Pattern(fTimeDelta);
	Check_Smash();
	Dash(fTimeDelta);
	Check_Skill_Timer(fTimeDelta);
	Make_Meteor(fTimeDelta);

	return Engine::CUnit::Update_GameObject(fTimeDelta);
}

_int CMasterSura::Check_Phase() {
if (!m_bNextPhase) { return OBJ_NOEVENT; }

	if (m_bPhase0) {
		m_bPhase0 = false;
		m_eMotion = MOTION_HOOD;
	}
	else if (m_bPhase1) {
		m_bPhase1 = false;
		m_eMotion = MOTION_DEAD;
	}

	if (m_eHood == HOOD_ENABLE && m_eMotion == MOTION_DEAD && m_tFrame[0].fChangeSec >= m_tFrame[0].fTimeSum && m_tFrame[0].iFrameStart == m_tFrame[0].iFrameEnd) {
		static_cast<CFinalBoss*>(Engine::Get_Scene())->Null_Boss();
		CSoundMgr::GetInstance()->StopSound(SOUND_BGM2);
		return OBJ_DEAD;
	}

	return OBJ_NOEVENT;
}

void CMasterSura::Phase_Pattern(const _float& fTimeDelta) {
if (m_eMotion == MOTION_HOOD || m_eMotion == MOTION_DEAD) { return; }

	if (m_iCurPhase == 0) {
		if (m_eGolemMotion == GOLEM_IDLE) { m_tPatternFrame.fTimeSum += fTimeDelta; }

		if (m_tPatternFrame.fTimeSum >= m_tPatternFrame.fChangeSec) {
			m_tPatternFrame.fTimeSum = 0.f;
			m_eGolemMotion = m_vecGolemMotion[m_tPatternFrame.iFrameStart];
			++(m_tPatternFrame.iFrameStart);
		}

		if (m_tPatternFrame.iFrameStart > m_tPatternFrame.iFrameEnd) {
			m_tPatternFrame.iFrameStart = 0;
			Swap_Phase0_Pattern();
		}
	}
	else if (m_iCurPhase == 1) {
		if (m_eMotion == MOTION_IDLE) { m_tPatternFrame.fTimeSum += fTimeDelta; if (m_iDashCnt < m_iDashMax) { Pattern_Dash(); } }

		if (m_tPatternFrame.fTimeSum >= m_tPatternFrame.fChangeSec && m_iDashCnt == m_iDashMax) {
			m_tPatternFrame.fTimeSum = 0.f;
			m_eMotion = m_vecMotion[m_tPatternFrame.iFrameStart];
			++(m_tPatternFrame.iFrameStart);
			m_iDashCnt = 0;
			m_iDashMax = rand() % 3;
		}

		if (m_tPatternFrame.iFrameStart > m_tPatternFrame.iFrameEnd) {
			m_tPatternFrame.iFrameStart = 0;
			Swap_Phase1_Pattern();
		}
		// �Ÿ��� 20 �̻��� ��� : Dash
		// �Ÿ��� 15 �̻��� ��� : Dash, RockSmash, Bombing, MiniLaser
		// �Ÿ��� 10 �̻��� ��� : Dash, RockSmash, Bombing, MiniLaser
		// �Ÿ���  5 �̻��� ��� : ShockNova, ???
		// �Ÿ���  5 �̸��� ��� : Back Dash, ShockNova
	}
}

void CMasterSura::Pattern_Bombing() {
_vec3 vPos { 0.f, 0.f, 0.f }, vLook { 0.f, 0.f, 1.f }, vTarget { 0.f, 0.f, 0.f }, vPos2 { 0.f, 0.f, 0.f }, vPos3 { 0.f, 0.f, 0.f }, vRight { 1.f, 0.f, 0.f };
m_pTransformCom->Get_Info(INFO_POS, &vPos);
Engine::Get_Player()->Get_Transform_Component()->Get_Info(INFO_POS, &vTarget);

	VEC3NORMAL(&vLook);
	VEC3NORMAL(&vRight);

	_float fAngle(0.f);
	POINT ptBoss { (_long)vPos.x, (_long)vPos.z }, ptPlayer { (_long)vTarget.x, (_long)vTarget.z };
	fAngle = Engine::CPipeline::Calc_Point_Angle(ptPlayer, ptBoss);

	_matrix matRot {};
	D3DXMatrixRotationY(&matRot, -fAngle);
	D3DXVec3TransformNormal(&vLook, &vLook, &matRot);
	D3DXVec3TransformNormal(&vRight, &vRight, &matRot);

	CSkill* pSkill = nullptr;

	if (m_iCurPhase == 0) {
		pSkill = CBombing::Create(m_pGraphicDev);
		NULL_CHECK_RETURN(pSkill, );
		static_cast<CBombing*>(pSkill)->Set_Pos(vPos.x, 0.01f, vPos.z);
		static_cast<CBombing*>(pSkill)->Set_StartTime(0.f);
		Engine::Add_MonsterSkill(pSkill);

		for (_uint i = 0; i < 13; ++i) {
			vPos += vLook * 4.f;

			pSkill = CBombing::Create(m_pGraphicDev);
			NULL_CHECK_RETURN(pSkill, );
			static_cast<CBombing*>(pSkill)->Set_Pos(vPos.x, 0.01f, vPos.z);
			static_cast<CBombing*>(pSkill)->Set_StartTime(0.1f * (i + 1));
			Engine::Add_MonsterSkill(pSkill);
		}
	}
	else if (m_iCurPhase == 1) {
		vPos -= (vLook * 48.f);
		vPos2 = vPos + (vRight * 4.f);
		vPos3 = vPos - (vRight * 4.f);

		pSkill = CBombing::Create(m_pGraphicDev);
		NULL_CHECK_RETURN(pSkill, );
		static_cast<CBombing*>(pSkill)->Set_Pos(vPos.x, 0.01f, vPos.z);
		static_cast<CBombing*>(pSkill)->Set_StartTime(0.f);
		Engine::Add_MonsterSkill(pSkill);

		pSkill = CBombing::Create(m_pGraphicDev);
		NULL_CHECK_RETURN(pSkill, );
		static_cast<CBombing*>(pSkill)->Set_Pos(vPos2.x, 0.01f, vPos2.z);
		static_cast<CBombing*>(pSkill)->Set_StartTime(0.f);
		Engine::Add_MonsterSkill(pSkill);

		pSkill = CBombing::Create(m_pGraphicDev);
		NULL_CHECK_RETURN(pSkill, );
		static_cast<CBombing*>(pSkill)->Set_Pos(vPos3.x, 0.01f, vPos3.z);
		static_cast<CBombing*>(pSkill)->Set_StartTime(0.f);
		Engine::Add_MonsterSkill(pSkill);

		for (_uint i = 0; i < 24; ++i) {
			vPos += vLook * 4.f;
			vPos2 += vLook * 4.f;
			vPos3 += vLook * 4.f;

			pSkill = CBombing::Create(m_pGraphicDev);
			NULL_CHECK_RETURN(pSkill, );
			static_cast<CBombing*>(pSkill)->Set_Pos(vPos.x, 0.01f, vPos.z);
			static_cast<CBombing*>(pSkill)->Set_StartTime(0.05f * (i + 1));
			Engine::Add_MonsterSkill(pSkill);

			pSkill = CBombing::Create(m_pGraphicDev);
			NULL_CHECK_RETURN(pSkill, );
			static_cast<CBombing*>(pSkill)->Set_Pos(vPos2.x, 0.01f, vPos2.z);
			static_cast<CBombing*>(pSkill)->Set_StartTime(0.05f * (i + 1));
			Engine::Add_MonsterSkill(pSkill);

			pSkill = CBombing::Create(m_pGraphicDev);
			NULL_CHECK_RETURN(pSkill, );
			static_cast<CBombing*>(pSkill)->Set_Pos(vPos3.x, 0.01f, vPos3.z);
			static_cast<CBombing*>(pSkill)->Set_StartTime(0.05f * (i + 1));
			Engine::Add_MonsterSkill(pSkill);
		}
	}

	AddShieldFromHealthPercentage(10.f);
}
```

</details>
', '{"title":"Wizard of Legend 모작 (DirectX9)","menu":"Wizard of Legend 모작","subtitle":"쿼터뷰 로그라이크 액션 게임 팀 프로젝트","thumbnail":"/media/thumbnails/wizard_of_legend.webp","role":"스킬 시스템, UI, 최종 보스(Master Sura)","youtube_id":"gHBg1JuK-28","period":"2024.07 (약 1개월)","members":"4인 (한규만[팀장], 이성호, 이세형, 김승태)","github":"https://github.com/Pyke-Lee/SR-Team-Project","tech":["C++","DirectX9","FMOD","HLSL"]}', '', 1, 30);
UPDATE pages SET html = '<h2 id="프로젝트-개요">프로젝트 개요</h2>
<p>쿼터뷰 로그라이크 액션 게임 Wizard of Legend를 DirectX9로 모작한 팀 프로젝트입니다.
4인이 함께 진행했으며, 자체 제작한 DirectX9 프레임워크(GameObject–Component 구조, 프로토타입 클론 방식) 위에 게임을 구현했습니다.
저는 이 프로젝트에서 <strong>스킬 캐스팅 시스템, 상태창 UI, 최종 보스(Master Sura)</strong>를 담당했습니다.</p>
<p>게임의 핵심 재미는 속성별 마법(불·공기·물·번개·혼돈)을 퀵슬롯에 장착해 조합하는 것이며, 각 스킬은 팀장이 설계한 <code>CSkill</code> 기반 구조 위에 실제 동작을 구현하는 방식으로 만들었습니다.</p>
<h2 id="스킬-캐스팅-시스템">스킬 캐스팅 시스템</h2>
<h3 id="퀵슬롯과-쿨다운-구조">퀵슬롯과 쿨다운 구조</h3>
<p>플레이어는 퀵슬롯 5개(좌클릭·스페이스·우클릭·Q·E)에 스킬을 장착합니다.
슬롯에 장착된 스킬은 <code>SKILL</code> 열거형 값으로, 슬롯별 쿨다운은 <code>COOLDOWN</code> 구조체 배열(<code>m_tCooldown</code>)로 관리합니다.
<code>Key_Input</code>에서 입력이 들어오면 해당 슬롯의 쿨다운을 확인한 뒤, 장착된 스킬에 맞는 <code>Cast_*</code> 함수를 호출합니다.</p>
<details class="code-block">
<summary>Player.h <span class="file-badge">플레이어 클래스 구조</span></summary><pre><code class="language-cpp">#pragma once

#include &quot;Unit.h&quot;
#include &quot;Define.h&quot;
#include &quot;Casting.h&quot;

BEGIN(Engine)

class CCalculator;

END

class CPlayer : public Engine::CUnit {
public:
enum PLAYERHOOD { HOOD_BEGIN = -1, RED, YELLOW, GRAY, HOOD_END };
enum PLAYERMOTION {
MOTION_BEGIN = -1,
IDLE,
RUN,
DASH,
DEAD,
PUNCH,
SLAM,
DANCE,
MOTION_END
};
enum PLAYERDIRECTION {
DIR_BEGIN = -1,
BACK,
FRONT,
LEFT,
RIGHT,
DIR_END
};
enum QUICKSLOT {
SLOT_LB,
SLOT_SPACE,
SLOT_RB,
SLOT_Q,
SLOT_E,
SLOT_END
};

private:
explicit CPlayer(LPDIRECT3DDEVICE9 pGraphicDevice);
virtual ~CPlayer() {}

public:
virtual HRESULT Ready_GameObject();
virtual _int Update_GameObject(const _float&amp; fTimeDelta);
virtual void LateUpdate_GameObject(const _float&amp; fTimeDelta);
virtual void Render_GameObject();

public:
const _bool&amp; Get_Casting() { return m_bCasting; }
const SKILL&amp; Get_QuickSlot(const QUICKSLOT&amp; eSlot) { return m_eQuickSlot[eSlot]; }
Engine::SKILL* Get_pQuickSlot() { return m_eQuickSlot; }
Engine::RELIC* Get_pRelicSlot() { return m_eRelicSlot; }
const PLAYERHOOD&amp; Get_Hood() { return m_eHood; }
const COOLDOWN&amp; Get_Cooldown(QUICKSLOT eSlot) { return m_tCooldown[eSlot]; }
_int Get_Direction() override { return (_int)m_eDirection; }

public:
void Set_QuickSlot(const QUICKSLOT&amp; eSlot, const SKILL&amp; eSkill) { m_eQuickSlot[eSlot] = eSkill; }
void Set_Hood(const PLAYERHOOD&amp; eHood) { m_eHood = eHood; }
void Set_Render(const _bool&amp; isRender) { m_bRender = isRender; }
void Set_Collision(const _bool&amp; bCollision) { m_bCollision = bCollision; }
void Get_Relic(const RELIC&amp; Relic);
void Equip_Relic(const RELIC&amp; Relic);
void Get_Skill(const SKILL&amp; Skill);
void Add_Relic_Stat(const RELIC&amp; Relic);
void Sub_Relic_Stat(const RELIC&amp; Relic);
void Set_Idle();
void Clear_State();
void Set_BackView() {
m_bCamera = true;
m_bFix = true;
}
void Set_QuaterView() {
m_bCamera = false;
m_bFix = false;
}
void Set_Rotation(const _float&amp; fRad);
void Change_Camera();
void Set_Motion(PLAYERMOTION eMotion) { m_eMotion = eMotion; }
void Set_Stun(const _bool&amp; bStun = true);
void Check_Stun(const _float&amp; fTimeDelta);
void Check_Hood();

	void Make_BigTeleport();
	void Make_SmallTeleport();
	const _bool&amp; Is_Teleport() { return m_bTeleport; }
	void Set_FinalBoss_Pos(const _float&amp; fX, const _float&amp; fZ) { m_vFinalBossPos = { fX, 1.5f, fZ }; }
	void Move_FinalBoss_Pos();
	void Set_Direction(PLAYERDIRECTION eDir) { m_eDirection = eDir; }
	void Set_Token(const _bool&amp; bToken) { m_bToken = bToken; }
	const _bool&amp; Get_Token() { return m_bToken; }
	virtual void	Add_Hp() override; 

public:
static CPlayer* Create(LPDIRECT3DDEVICE9 pGraphicDev);

private:
HRESULT Add_Component();
void Key_Input(const _float&amp; fTimeDelta);
void Mouse_Move(const _float&amp; fTimeDelta);
void Mouse_Fix();
void Move_Frame(const _float&amp; fTimeDelta);
void Update_Cooldown(const _float&amp; fTimeDelta);
void Resurrection();

private:
void Cast_Casting();
void Cast_ShockNova();
void Cast_DistortionBeam();
void Cast_NullParade();
void Cast_ChaosAssault();
void Cast_RagingInferno();
void Cast_SnowflakeChakrams();
void Cast_FlameDash();
void Cast_WindSlash();
void Cast_ChaosCrusher();

	void Teleport();
	void Find_EndPoint(_vec3&amp; vEndPoint);

private:
virtual void After_Hit(
const _bool&amp; isCri,
const _int&amp; Damage,
const DAMAGETYPE&amp; damagetype,
const _vec3&amp; vInverseDir) override;

private:
virtual void Free();

private:
Engine::CCalculator* m_pCalculatorCom = nullptr;
Engine::CTexture* m_pTextureCom[PLAYERHOOD::HOOD_END][PLAYERMOTION::MOTION_END][PLAYERDIRECTION::DIR_END];

	FRAME m_tFrame;

	PLAYERHOOD m_eHood = PLAYERHOOD::RED;
	PLAYERHOOD m_ePreHood = PLAYERHOOD::HOOD_END;
	PLAYERMOTION m_eMotion = PLAYERMOTION::RUN;
	PLAYERDIRECTION m_eDirection = PLAYERDIRECTION::BACK;

	_bool m_bToken = false;
	_bool m_bDead = false;
	_bool m_bStun = false;
	_bool m_bDash = false;
	_bool m_bCamera = false;
	_bool m_bFix = false;
	_bool m_bPunch = false;
	_bool m_bSlam = false;
	_bool m_bCasting = false;
	_float m_fSpeed = 16.f;
	_float m_fDashTimer {};
	_float m_fStunTimeSum = 0.f;
	_float m_fStunDuration = 1.5f;
	_bool m_bSuperCarrotCake = false;
	_int m_iSuperCarrotCake = 0;
	_int m_iSuperCarrotCakeMax = 75;

	// Teleport
	_vec3 m_vTargetPos {};
	_vec3 m_vTeleportDir {};
	_float m_fTeleportDistance = 7.f;
	_float m_fTeleportCoolTime = 0.7f;
	_float m_fTeleportTimer = m_fTeleportCoolTime;
	_bool m_bTeleport {};
	_bool m_bMakeSmallTelport {};

	CSkill* m_pCasting = nullptr;

	Engine::SKILL m_eQuickSlot[SLOT_END] = {AIR_WIND_SLASH, SKILL_NONE, SKILL_NONE, SKILL_NONE, SKILL_NONE };
	//Engine::SKILL m_eQuickSlot[SLOT_END] = { CHAOS_CHAOS_CRUSHER, CHAOS_CHAOTIC_RIFT, CHAOS_NULL_PARADE, CHAOS_DISTORTION_BEAM, CHAOS_DEATH_TORNADO };
	COOLDOWN m_tCooldown[SLOT_END] = {};

	//	Gyuman Temp Add
	Engine::RELIC m_eRelicSlot[10] = { MISC_ROXELS_PENDULUM, RELIC_NONE, RELIC_NONE, RELIC_NONE, RELIC_NONE,
									  RELIC_NONE, RELIC_NONE, RELIC_NONE, RELIC_NONE, RELIC_NONE };
	_int m_iRelicCount = 1;

	_bool m_bRender = true;

	_vec3 m_vFinalBossPos { 0.f, 0.f, 0.f };
};
</code></pre>
</details><p><code>Key_Input</code>은 이동(WASD)·대시(스페이스)·공격(마우스/Q/E) 입력을 처리합니다.
공격 입력마다 해당 슬롯의 쿨다운이 남아 있는지 먼저 검사하고, 쿨다운이 끝났을 때만 장착된 스킬에 맞는 <code>Cast_*</code> 함수를 호출합니다.
대시 중에는 삼각함수(<code>cosf</code>) 기반 감속 곡선으로 이동을 처리합니다.</p>
<details class="code-block">
<summary>Player.cpp — Key_Input <span class="file-badge">입력·쿨다운·캐스팅 분기</span></summary><pre><code class="language-cpp">void CPlayer::Key_Input(const _float &amp;fTimeDelta)
{
	// INFO UI 온 오프
	if (Engine::Get_DIKeyDown(DIK_TAB) &amp;&amp; (!Engine::Is_ActiveUI() || Engine::Get_Render(CUIMgr::UI_ID::INFO)))
	{
		CSoundMgr::GetInstance()-&gt;PlaySound(L&quot;Player/PaperFlap3.wav&quot;, SOUND_EFFECT, 0.8f); // 플레이어 정보창 사운드
		if (Engine::Get_Render(CUIMgr::UI_ID::INFO))
		{
			Engine::InActive_UI(CUIMgr::UI_ID::INFO);
		}
		else
		{
			Engine::Active_UI(CUIMgr::UI_ID::INFO);
		}
	}

	if (Engine::Get_DIKeyDown(DIK_ESCAPE) &amp;&amp; Engine::Get_Render(CUIMgr::UI_ID::INFO))
	{
		CSoundMgr::GetInstance()-&gt;PlaySound(L&quot;Player/PaperFlap3.wav&quot;, SOUND_EFFECT, 0.8f); // ESC 키 사운드
		Engine::InActive_UI(CUIMgr::UI_ID::INFO);
	}
		

	if (CUIMgr::GetInstance()-&gt;Is_ActiveUI())
	{
		return;
	}

	_vec3 vDirX{0.f, 0.f, 0.f}, vDirZ{0.f, 0.f, 0.f};

	m_pTransformCom-&gt;Get_Info(INFO_LOOK, &amp;vDirZ);
	m_pTransformCom-&gt;Get_Info(INFO_RIGHT, &amp;vDirX);
	VEC3NORMAL(&amp;vDirX);
	VEC3NORMAL(&amp;vDirZ);

	if (!m_bDead &amp;&amp; !m_bDash &amp;&amp; !m_bPunch &amp;&amp; !m_bSlam &amp;&amp; !m_bStun)
	{
		if (Engine::Get_DIKeyState(DIK_W) &amp; 0x80)
		{
			m_pTransformCom-&gt;Move_Pos(&amp;vDirZ, fTimeDelta, m_fSpeed);
			if (m_eDirection != PLAYERDIRECTION::BACK || m_eMotion != PLAYERMOTION::RUN)
			{
				m_eMotion = PLAYERMOTION::RUN;
				m_eDirection = PLAYERDIRECTION::BACK;
				m_tFrame.iFrameStart = 0;
				m_tFrame.iFrameEnd = 5;
				m_tFrame.fChangeSec = 0.1f;
				m_tFrame.fTimeSum = 0.f;
				//CSoundMgr::GetInstance()-&gt;PlaySound(L&quot;Player/PlayerFootstep.wav&quot;, SOUND_EFFECT, 0.6f); // 걷기 사운드
			}
		}
		else if (Engine::Get_DIKeyState(DIK_S) &amp; 0x80)
		{
			m_pTransformCom-&gt;Move_Pos(&amp;vDirZ, fTimeDelta, -m_fSpeed);
			if (m_eDirection != PLAYERDIRECTION::FRONT || m_eMotion != PLAYERMOTION::RUN)
			{
				m_eMotion = PLAYERMOTION::RUN;
				m_eDirection = PLAYERDIRECTION::FRONT;
				m_tFrame.iFrameStart = 0;
				m_tFrame.iFrameEnd = 5;
				m_tFrame.fChangeSec = 0.1f;
				m_tFrame.fTimeSum = 0.f;
				//CSoundMgr::GetInstance()-&gt;PlaySound(L&quot;Player/PlayerFootstep.wav&quot;, SOUND_EFFECT, 0.6f); // 걷기 사운드
			}
		}
		else if (Engine::Get_DIKeyState(DIK_A) &amp; 0x80)
		{
			m_pTransformCom-&gt;Move_Pos(&amp;vDirX, fTimeDelta, -m_fSpeed);
			if (m_eDirection != PLAYERDIRECTION::LEFT || m_eMotion != PLAYERMOTION::RUN)
			{
				m_eMotion = PLAYERMOTION::RUN;
				m_eDirection = PLAYERDIRECTION::LEFT;
				m_tFrame.iFrameStart = 0;
				m_tFrame.iFrameEnd = 3;
				m_tFrame.fChangeSec = 0.1f;
				m_tFrame.fTimeSum = 0.f;
				//CSoundMgr::GetInstance()-&gt;PlaySound(L&quot;Player/PlayerFootstep.wav&quot;, SOUND_EFFECT, 0.6f); // 걷기 사운드
			}
		}
		else if (Engine::Get_DIKeyState(DIK_D) &amp; 0x80)
		{
			m_pTransformCom-&gt;Move_Pos(&amp;vDirX, fTimeDelta, m_fSpeed);
			if (m_eDirection != PLAYERDIRECTION::RIGHT || m_eMotion != PLAYERMOTION::RUN)
			{
				m_eMotion = PLAYERMOTION::RUN;
				m_eDirection = PLAYERDIRECTION::RIGHT;
				m_tFrame.iFrameStart = 0;
				m_tFrame.iFrameEnd = 3;
				m_tFrame.fChangeSec = 0.1f;
				m_tFrame.fTimeSum = 0.f;
				//CSoundMgr::GetInstance()-&gt;PlaySound(L&quot;Player/PlayerFootstep.wav&quot;, SOUND_EFFECT, 0.6f); // 걷기 사운드
			}
		}
		else
		{
			m_eMotion = PLAYERMOTION::IDLE;
			m_tFrame.iFrameStart = 0;
			m_tFrame.iFrameEnd = 0;
			m_tFrame.fChangeSec = 0.f;
			m_tFrame.fTimeSum = 0.f;
		}

		if (!m_bDead)
		{
			if (Engine::Get_DIKeyDown(DIK_SPACE))
			{
				if (m_bDash || (m_eQuickSlot[SLOT_SPACE] == CHAOS_CHAOTIC_RIFT &amp;&amp; m_fTeleportTimer &lt; m_fTeleportCoolTime))
				{
					return;
				}

				m_fDashTimer = 0.f;
				m_fTeleportTimer = 0.f;
				m_bDash = true;
				m_eMotion = PLAYERMOTION::DASH;
				m_tFrame.iFrameStart = 0;

				if (m_eQuickSlot[SLOT_SPACE] == SKILL_NONE || ((m_eQuickSlot[SLOT_SPACE] == CHAOS_CHAOTIC_RIFT || m_eQuickSlot[SLOT_SPACE] == FIRE_FLAME_DASH) &amp;&amp; m_tCooldown[SLOT_SPACE].fCooldown &gt; m_tCooldown[SLOT_SPACE].fTimeSum)) {
					CSoundMgr::GetInstance()-&gt;PlaySound(L&quot;Player/StandardDash.wav&quot;, SOUND_EFFECT, 0.7f); // 대쉬 키 사운드
				}

				if (m_eDirection == PLAYERDIRECTION::BACK)
				{
					m_tFrame.iFrameEnd = 2;
				}
				else if (m_eDirection == PLAYERDIRECTION::FRONT)
				{
					m_tFrame.iFrameEnd = 3;
				}
				else if (m_eDirection == PLAYERDIRECTION::LEFT || m_eDirection == PLAYERDIRECTION::RIGHT)
				{
					m_tFrame.iFrameEnd = 5;
				}
				m_tFrame.fChangeSec = 0.2f;
				m_tFrame.fTimeSum = 0.f;

				switch (m_eQuickSlot[SLOT_SPACE]) {
				case FIRE_FLAME_DASH:
					Cast_FlameDash();
					break;

				case CHAOS_CHAOTIC_RIFT:
					Make_BigTeleport();
					break;
				}
			}

			if (Engine::Get_DIMouseDown(DIM_LB))
			{
				if (!m_bPunch)
				{
					m_eMotion = PLAYERMOTION::PUNCH;
					m_tFrame.iFrameStart = 0;
					m_tFrame.iFrameEnd = 1;
					m_tFrame.fChangeSec = 0.15f;
					m_tFrame.fTimeSum = 0.f;
					m_bPunch = true;

					if (m_tCooldown[SLOT_LB].fCooldown &gt; m_tCooldown[SLOT_LB].fTimeSum)
					{
						return;
					}

					if (m_bCamera)
					{
						m_eDirection = PLAYERDIRECTION::BACK;
					}

					switch (m_eQuickSlot[SLOT_LB])
					{
					case AIR_WIND_SLASH:
						CSoundMgr::GetInstance()-&gt;PlaySound(L&quot;Player/StandardSpinSingle.wav&quot;, SOUND_EFFECT, 0.8f);
						Cast_WindSlash();
						break;

					case CHAOS_CHAOS_CRUSHER:
						CSoundMgr::GetInstance()-&gt;PlaySound(L&quot;Skill/Chaos/ChaosBeamStart.wav&quot;, SOUND_EFFECT, 0.8f);
						Cast_ChaosCrusher();
						break;
					}
				}
			}

			if (Engine::Get_DIMouseDown(DIM_RB))
			{
				if (m_tCooldown[SLOT_RB].fCooldown &gt; m_tCooldown[SLOT_RB].fTimeSum)
				{
					return;
				}

				switch (m_eQuickSlot[SLOT_RB])
				{
				case FIRE_RAGING_INFERNO:
					CSoundMgr::GetInstance()-&gt;PlaySound(L&quot;Skill/Fire/FlameSpinUp.wav&quot;, SOUND_EFFECT, 0.8f);
					Cast_RagingInferno();
					break;

				case CHAOS_NULL_PARADE:
					Cast_NullParade();
					break;
				}
			}

			if (Engine::Get_DIKeyState(DIK_Q))
			{
				if (m_tCooldown[SLOT_Q].fCooldown &gt; m_tCooldown[SLOT_Q].fTimeSum)
				{
					return;
				}

				switch (m_eQuickSlot[SLOT_Q])
				{
				case LIGHTNING_SHOCK_NOVA:
					Cast_Casting();
					break;

				case CHAOS_DISTORTION_BEAM:
					Cast_DistortionBeam();
					break;
				}
			}

			if (Engine::Get_DIKeyDown(DIK_E))
			{
				if (m_tCooldown[SLOT_E].fCooldown &gt; m_tCooldown[SLOT_E].fTimeSum)
				{
					return;
				}

				switch (m_eQuickSlot[SLOT_E])
				{
				case WATER_SNOWFLAKE_CHAKRAMS:
					CSoundMgr::GetInstance()-&gt;PlaySound(L&quot;Skill/waterSnowLake.wav&quot;, SOUND_EFFECT, 0.8f);
					Cast_SnowflakeChakrams();
					break;

				case CHAOS_DEATH_TORNADO:
					CSoundMgr::GetInstance()-&gt;PlaySound(L&quot;Skill/Chaos/waterSnowLake.wav&quot;, SOUND_EFFECT, 0.8f);
					Cast_ChaosAssault();
					break;
				}
			}

			if (Engine::Get_DIKeyDown(DIK_F5))
			{
				Change_Camera();
			}
		}
	}
	
	if (!m_bDead &amp;&amp; !m_bDash &amp;&amp; !m_bPunch &amp;&amp; !m_bStun) {
		if (Engine::Get_DIKeyState(DIK_Q)) {
			if (m_tCooldown[SLOT_Q].fCooldown &gt; m_tCooldown[SLOT_Q].fTimeSum) {
				return;
			}

			switch (m_eQuickSlot[SLOT_Q]) {
			case LIGHTNING_SHOCK_NOVA:
				Cast_Casting();
				break;

			case CHAOS_DISTORTION_BEAM:
				Cast_DistortionBeam();
				break;
			}
		}
	}

	if (m_bDash)
	{
		_vec3 vLook{};
		_matrix matRotation{};
		m_pTransformCom-&gt;Get_Info(INFO::INFO_LOOK, &amp;vLook);
		vLook.y = 0.f;
		D3DXVec3Normalize(&amp;vLook, &amp;vLook);

		switch (m_eDirection)
		{
		case PLAYERDIRECTION::LEFT:
			D3DXMatrixRotationY(&amp;matRotation, D3DXToRadian(270.f));
			D3DXVec3TransformNormal(&amp;vLook, &amp;vLook, &amp;matRotation);
			m_fDashTimer += fTimeDelta;
			m_pTransformCom-&gt;Move_Pos(&amp;vLook, 0.1f, 4.5f * cosf(D3DXToRadian(190.f * m_fDashTimer)));
			break;
		case PLAYERDIRECTION::RIGHT:
			D3DXMatrixRotationY(&amp;matRotation, D3DXToRadian(90.f));
			D3DXVec3TransformNormal(&amp;vLook, &amp;vLook, &amp;matRotation);
			m_fDashTimer += fTimeDelta;
			m_pTransformCom-&gt;Move_Pos(&amp;vLook, 0.1f, 4.5f * cosf(D3DXToRadian(190.f * m_fDashTimer)));
			break;
		case PLAYERDIRECTION::BACK:
			m_fDashTimer += fTimeDelta;
			m_pTransformCom-&gt;Move_Pos(&amp;vLook, 0.1f, 4.5f * cosf(D3DXToRadian(190.f * m_fDashTimer)));
			break;
		case PLAYERDIRECTION::FRONT:
			D3DXMatrixRotationY(&amp;matRotation, D3DXToRadian(180.f));
			D3DXVec3TransformNormal(&amp;vLook, &amp;vLook, &amp;matRotation);
			m_fDashTimer += fTimeDelta;
			m_pTransformCom-&gt;Move_Pos(&amp;vLook, 0.1f, 4.5f * cosf(D3DXToRadian(190.f * m_fDashTimer)));
			break;
		}

		// Check Over TargetPos
		_vec3 vPlayerPos{};
		m_pTransformCom-&gt;Get_Info(INFO_POS, &amp;vPlayerPos);
		if (m_bTeleport)
		{
			if (D3DXVec3Dot(&amp;vLook, &amp;(vPlayerPos - m_vTargetPos)) &gt; 0.f)
				m_pTransformCom-&gt;Set_Pos(m_vTargetPos);
		}

		if (m_bTeleport)
			Make_SmallTeleport();
	}

#pragma region DEBUG KEY
if (Engine::Get_DIKeyDown(DIK_F1)) { if (m_bDead) { Resurrection(); } } // 부활
else if (Engine::Get_DIKeyDown(DIK_F2)) { m_iHp = m_iMaxHp; } // 체력 100% 회복
else if (Engine::Get_DIKeyDown(DIK_F3)) { m_iMana = m_iMaxMana; } // 마나 100% 회복
#ifdef _DEBUG
else if (Engine::Get_DIKeyDown(DIK_F4)) { m_iMoney += 1000; } // 골드 1000 획득
else if (Engine::Get_DIKeyDown(DIK_F8)) { _vec3 vPos { 0.f, 0.f, 0.f }; m_pTransformCom-&gt;Get_Info(INFO::INFO_POS, &amp;vPos); cout &lt;&lt; vPos.x &lt;&lt; &quot; &quot; &lt;&lt; vPos.y &lt;&lt; &quot; &quot; &lt;&lt; vPos.z &lt;&lt; endl; } // 콘솔에 위치 정보 출력
#endif
#pragma endregion
}
</code></pre>
</details><p><code>Update_Cooldown</code>은 매 프레임 모든 슬롯의 쿨다운 타이머를 누적합니다.
<code>Cast_ShockNova</code>는 마나를 소모하는 강화 캐스팅으로, 마나가 가득 찼을 때(<code>m_iMana == m_iMaxMana</code>)는 상하좌우 4방향에, 그렇지 않으면 중앙 한 곳에만 스킬을 생성합니다.
스킬을 생성한 뒤에는 해당 스킬의 쿨다운 값을 슬롯에 설정합니다.</p>
<details class="code-block">
<summary>Player.cpp — Update_Cooldown / Cast_ShockNova <span class="file-badge">쿨다운 갱신·마나 소모 캐스팅</span></summary><pre><code class="language-cpp">void CPlayer::Update_Cooldown(const _float &amp;fTimeDelta)
{
	for (_uint i = 0; i &lt; SLOT_END; ++i)
	{
		if (m_tCooldown[i].fCooldown &gt; m_tCooldown[i].fTimeSum)
		{
			m_tCooldown[i].fTimeSum += fTimeDelta;
		}
		if (m_tCooldown[i].fCooldown &lt; m_tCooldown[i].fTimeSum)
		{
			m_tCooldown[i].fCooldown = m_tCooldown[i].fTimeSum;
		}
	}
}

void CPlayer::Cast_ShockNova()
{
if (m_tCooldown[SLOT_Q].fCooldown &gt; m_tCooldown[SLOT_Q].fTimeSum)
{
return;
}

	CSkill *pSkill = nullptr;

	if (m_iMana == m_iMaxMana)
	{
		m_iMana = 0;

		pSkill = CShockNova::Create(m_pGraphicDev);
		NULL_CHECK_RETURN(pSkill, );
		dynamic_cast&lt;CShockNova *&gt;(pSkill)-&gt;Set_Direction(CShockNova::LEFT);
		Engine::Add_PlayerSkill(pSkill);

		pSkill = CShockNova::Create(m_pGraphicDev);
		NULL_CHECK_RETURN(pSkill, );
		dynamic_cast&lt;CShockNova *&gt;(pSkill)-&gt;Set_Direction(CShockNova::RIGHT);
		Engine::Add_PlayerSkill(pSkill);

		pSkill = CShockNova::Create(m_pGraphicDev);
		NULL_CHECK_RETURN(pSkill, );
		dynamic_cast&lt;CShockNova *&gt;(pSkill)-&gt;Set_Direction(CShockNova::UP);
		Engine::Add_PlayerSkill(pSkill);

		pSkill = CShockNova::Create(m_pGraphicDev);
		NULL_CHECK_RETURN(pSkill, );
		dynamic_cast&lt;CShockNova *&gt;(pSkill)-&gt;Set_Direction(CShockNova::DOWN);
		Engine::Add_PlayerSkill(pSkill);
	}
	else
	{
		pSkill = CShockNova::Create(m_pGraphicDev);
		NULL_CHECK_RETURN(pSkill, );
		dynamic_cast&lt;CShockNova *&gt;(pSkill)-&gt;Set_Direction(CShockNova::CENTER);
		Engine::Add_PlayerSkill(pSkill);
	}

	m_tCooldown[SLOT_Q] = {pSkill-&gt;Get_CoolDown(), 0.f};
}
</code></pre>
</details><h2 id="속성별-스킬-구현">속성별 스킬 구현</h2>
<p><code>CSkill</code> 기반 클래스의 구조와 프레임은 팀장이 설계했고, 저는 그 위에서 각 속성 스킬의 실제 동작(생성·방향·프레임·충돌)을 구현했습니다.</p>
<h3 id="shocknova-번개">ShockNova (번개)</h3>
<p>번개 속성 스킬로, <code>Set_Direction</code>으로 플레이어 기준 상하좌우 또는 중앙에 노바를 배치합니다.
플레이어의 Look·Right 벡터를 정규화해 방향별 위치를 계산하고, 원형 충돌체(<code>Set_Default_Circle</code>)를 설정합니다.
<code>Move_Frame</code>으로 스프라이트 프레임을 진행하고, 마지막 프레임에 도달하면 스스로 소멸합니다.</p>
<details class="code-block">
<summary>ShockNova.cpp <span class="file-badge">번개 노바 스킬</span></summary><pre><code class="language-cpp">#include &quot;stdafx.h&quot;
#include &quot;ShockNova.h&quot;
#include &quot;Export_System.h&quot;
#include &quot;Export_Utility.h&quot;
#include &quot;Player.h&quot;
#include &quot;SoundMgr.h&quot;

CShockNova::CShockNova(LPDIRECT3DDEVICE9 pGraphicDevice) : Engine::CSkill(pGraphicDevice) {
}

HRESULT CShockNova::Ready_GameObject() {
FAILED_CHECK_RETURN(Add_Component(), E_FAIL);
m_pTransformCom-&gt;Set_Scale(8.f, 8.f, 8.f);
m_pTransformCom-&gt;Set_Rotation(ROT_X, D3DXToRadian(90.f));
m_tFrame.iFrameStart = 0;
m_tFrame.iFrameEnd = 7;
m_tFrame.fChangeSec = 0.1f;
m_tFrame.fTimeSum = 0.f;
m_bCollision = true;

	m_fCooldown = 8.f;

	// ������ �Ը� �ۼ�
	m_pTransformCom-&gt;Update_Component(0.f);
	m_pCollider-&gt;Set_Default_Circle(m_pTransformCom, 7.5f);
	m_eSkillType = LIGHTNING_SHOCK_NOVA;
	m_fAttackDelay = 1.f;

	CSoundMgr::GetInstance()-&gt;PlaySound(L&quot;Skill/Light/LightningBurst.wav&quot;, SOUND_EFFECT, 0.8f);

	return S_OK;
}

_int CShockNova::Update_GameObject(const _float&amp; fTimeDelta) {
Move_Frame(fTimeDelta);

	if (m_bDead) { CSoundMgr::GetInstance()-&gt;StopSound(SOUND_EFFECT); return OBJ_DEAD; }

	return Engine::CSkill::Update_GameObject(fTimeDelta);
}

void CShockNova::LateUpdate_GameObject(const _float&amp; fTimeDelta) {
Engine::CSkill::LateUpdate_GameObject(fTimeDelta);
}

void CShockNova::Render_GameObject() {
m_pGraphicDev-&gt;SetTransform(D3DTS_WORLD, m_pTransformCom-&gt;Get_WorldMatrix());
m_pGraphicDev-&gt;SetRenderState(D3DRS_CULLMODE, D3DCULL_NONE);

	m_pTextureCom-&gt;Render_Texture(m_tFrame.iFrameStart);
	m_pBufferCom-&gt;Render_Buffer();

	m_pGraphicDev-&gt;SetRenderState(D3DRS_CULLMODE, D3DCULL_CCW);
}

void CShockNova::Set_Direction(SkillDir eDir) {
CTransform* pPlayerTransform = dynamic_cast&lt;CTransform*&gt;(Engine::Get_Component(ID_DYNAMIC, L&quot;GameLogic&quot;, L&quot;Player&quot;, L&quot;Com_Transform&quot;));
_vec3 vPos { 0.f, 0.f, 0.f }, vLook { 0.f, 0.f, 0.f }, vRight { 0.f, 0.f, 0.f };
pPlayerTransform-&gt;Get_Info(INFO_POS, &amp;vPos);
pPlayerTransform-&gt;Get_Info(INFO_LOOK, &amp;vLook);
pPlayerTransform-&gt;Get_Info(INFO_RIGHT, &amp;vRight);
VEC3NORMAL(&amp;vLook);
VEC3NORMAL(&amp;vRight);

	switch (eDir) {
		case SkillDir::LEFT:
			vPos -= vRight * 6.f;
			break;

		case SkillDir::RIGHT:
			vPos += vRight * 6.f;
			break;

		case SkillDir::UP:
			vPos += vLook * 6.f;
			break;

		case SkillDir::DOWN:
			vPos -= vLook * 6.f;
			break;
	}

	m_pTransformCom-&gt;Set_Pos(vPos.x, 0.1f, vPos.z);
}

void CShockNova::Set_Pos(CTransform* pTransform) {
_vec3 vPos { 0.f, 0.f, 0.f };
pTransform-&gt;Get_Info(INFO_POS, &amp;vPos);

	m_pTransformCom-&gt;Set_Pos(vPos.x, 0.1f, vPos.z);
}

void CShockNova::Attack_Routine(CUnit* Target)
{
//_vec3 vPlayerPos{}, vTargetPos{};
//CTransform* pPlayerTransform = Engine::Get_Player()-&gt;Get_Transform_Component();
//pPlayerTransform-&gt;Get_Info(INFO_POS, &amp;vPlayerPos);
//Target-&gt;Get_Transform_Component()-&gt;Get_Info(INFO_POS, &amp;vTargetPos);

	//vPlayerPos.y = 0.f;
	//vTargetPos.y = 0.f;

	//static_cast&lt;CPlayer*&gt;(Engine::Get_Player())-&gt;Add_Mana(5);

	//_vec3 vCenterPos{};
	//m_pTransformCom-&gt;Get_Info(INFO_POS, &amp;vCenterPos);
	//Target-&gt;Take_Attack(5, 0.1f, vTargetPos - vPlayerPos, 1, 0.5f, vCenterPos, PROPERTY::LIGHTNING);
}

CShockNova* CShockNova::Create(LPDIRECT3DDEVICE9 pGraphicDevice) {
CShockNova* pInstance = new CShockNova(pGraphicDevice);

	if (FAILED(pInstance-&gt;Ready_GameObject())) {
		MSG_BOX(&quot;ShockNova Create Failed&quot;);
		Engine::Safe_Release(pInstance);
	}

	return pInstance;
}

HRESULT CShockNova::Add_Component() {
CComponent* pComponent = nullptr;

	pComponent = m_pBufferCom = dynamic_cast&lt;CRcTex*&gt;(Engine::Clone_Proto(L&quot;Proto_RcTex&quot;));
	NULL_CHECK_RETURN(pComponent, E_FAIL);
	m_mapComponent[ID_STATIC].insert({ L&quot;Com_Buffer&quot;, pComponent });

	pComponent = m_pTransformCom = dynamic_cast&lt;CTransform*&gt;(Engine::Clone_Proto(L&quot;Proto_Transform&quot;));
	NULL_CHECK_RETURN(pComponent, E_FAIL);
	m_mapComponent[ID_DYNAMIC].insert({ L&quot;Com_Transform&quot;, pComponent });

	pComponent = m_pTextureCom = dynamic_cast&lt;CTexture*&gt;(Engine::Clone_Proto(L&quot;Proto_Skill_ShockNova&quot;));
	NULL_CHECK_RETURN(pComponent, E_FAIL);
	m_mapComponent[ID_STATIC].insert({ L&quot;Com_Texture&quot;, pComponent });

	pComponent = m_pCollider = dynamic_cast&lt;CCollider*&gt;(Engine::Clone_Proto(L&quot;Proto_Collider&quot;));
	NULL_CHECK_RETURN(pComponent, E_FAIL);
	m_mapComponent[ID_STATIC].insert({ L&quot;Com_Collider&quot;, pComponent });

	return S_OK;
}

void CShockNova::Move_Frame(const _float&amp; fTimeDelta) {
if (m_tFrame.fChangeSec &lt; m_tFrame.fTimeSum &amp;&amp; m_tFrame.fChangeSec != 0.f) {
++m_tFrame.iFrameStart;
m_tFrame.fTimeSum = 0.f;
}
else { m_tFrame.fTimeSum += fTimeDelta; }

	if (m_tFrame.iFrameStart &gt; m_tFrame.iFrameEnd) { m_bDead = true; }
}

void CShockNova::Free() {
Engine::CSkill::Free();
}
</code></pre>
</details><h3 id="windslash-공기">WindSlash (공기)</h3>
<p>기본 근접 공격으로 쓰이는 공기 속성 참격입니다.
<code>Set_Direction</code>에서 플레이어가 바라보는 각도(<code>fAngle</code>)에 방향별 오프셋을 더해 참격을 회전시키고, 좌우 텍스처 중 하나를 무작위로 골라(<code>m_bRight</code>) 좌우 스윙을 표현합니다.
사각 충돌체(<code>Set_Default_Square</code>)를 사용하며, 충돌 횟수가 일정 수(4)에 도달하면 충돌을 꺼서 다단 히트를 제한합니다.</p>
<details class="code-block">
<summary>WindSlash.cpp <span class="file-badge">공기 참격 스킬</span></summary><pre><code class="language-cpp">#include &quot;stdafx.h&quot;
#include &quot;WindSlash.h&quot;
#include &quot;Export_System.h&quot;
#include &quot;Export_Utility.h&quot;
#include &quot;Player.h&quot;

CWindSlash::CWindSlash(LPDIRECT3DDEVICE9 pGraphicDevice) : Engine::CSkill(pGraphicDevice) {
}

HRESULT CWindSlash::Ready_GameObject() {
FAILED_CHECK_RETURN(Add_Component(), E_FAIL);
m_pTransformCom-&gt;Set_Scale(2.f, 2.f, 1.f);
m_pTransformCom-&gt;Set_Rotation(ROT_X, D3DXToRadian(90.f));
m_tFrame.iFrameStart = 0;
m_tFrame.iFrameEnd = 6;
m_tFrame.fChangeSec = 0.1f;
m_tFrame.fTimeSum = 0.f;
m_bCollision = true;
m_fCooldown = 0.3f;
m_eSkillType = AIR_WIND_SLASH;

	// ������ �Ը� �ۼ�
	m_pTransformCom-&gt;Update_Component(0.f);
	m_pCollider-&gt;Set_Default_Square(m_pTransformCom, 3.0f, 3.0f);

	// ��ų ������ ����
	m_fAttackDelay = 5.f;

	return S_OK;
}

_int CWindSlash::Update_GameObject(const _float&amp; fTimeDelta) {
Move_Frame(fTimeDelta);

	if (m_bDead) { return OBJ_DEAD; }

	if (m_pCollider-&gt;Get_Collision_Count() == 4)
		m_bCollision = false;

	return Engine::CSkill::Update_GameObject(fTimeDelta);
}

void CWindSlash::LateUpdate_GameObject(const _float&amp; fTimeDelta) {
Engine::CSkill::LateUpdate_GameObject(fTimeDelta);
}

void CWindSlash::Render_GameObject() {
m_pGraphicDev-&gt;SetTransform(D3DTS_WORLD, m_pTransformCom-&gt;Get_WorldMatrix());
m_pGraphicDev-&gt;SetRenderState(D3DRS_CULLMODE, D3DCULL_NONE);

	//m_pGraphicDev-&gt;SetTextureStageState(0, D3DTSS_ALPHAOP, D3DTOP_MODULATE);
	//m_pGraphicDev-&gt;SetTextureStageState(0, D3DTSS_ALPHAARG1, D3DTA_TEXTURE);
	//m_pGraphicDev-&gt;SetTextureStageState(0, D3DTSS_ALPHAARG2, D3DTA_TFACTOR);
	//m_pGraphicDev-&gt;SetRenderState(D3DRS_TEXTUREFACTOR, D3DCOLOR_ARGB(100, 255, 255, 255));
	m_pTextureCom[(_int)(m_bRight)]-&gt;Render_Texture(m_tFrame.iFrameStart);
	m_pBufferCom-&gt;Render_Buffer();
	//m_pGraphicDev-&gt;SetTextureStageState(0, D3DTSS_ALPHAOP, D3DTOP_SELECTARG1);

	m_pGraphicDev-&gt;SetRenderState(D3DRS_CULLMODE, D3DCULL_CCW);
}

void CWindSlash::Set_Direction(SkillDir eDir, const _float&amp; fAngle) {
CTransform* pPlayerTransform = dynamic_cast&lt;CTransform*&gt;(Engine::Get_Component(ID_DYNAMIC, L&quot;GameLogic&quot;, L&quot;Player&quot;, L&quot;Com_Transform&quot;));
_vec3 vPos { 0.f, 0.f, 0.f }, vLook { 0.f, 0.f, 0.f }, vRight { 0.f, 0.f, 0.f };
pPlayerTransform-&gt;Get_Info(INFO_POS, &amp;vPos);
pPlayerTransform-&gt;Get_Info(INFO_LOOK, &amp;vLook);
pPlayerTransform-&gt;Get_Info(INFO_RIGHT, &amp;vRight);
VEC3NORMAL(&amp;vLook);
VEC3NORMAL(&amp;vRight);

	switch (eDir) {
		case SkillDir::LEFT:
			m_pTransformCom-&gt;Rotation(ROT_Y, (fAngle + D3DXToRadian(270.f)));
			vPos -= vRight * 1.5f;
			break;

		case SkillDir::RIGHT:
			m_pTransformCom-&gt;Rotation(ROT_Y, (fAngle + D3DXToRadian(90.f)));
			vPos += vRight * 1.5f;
			break;

		case SkillDir::UP:
			m_pTransformCom-&gt;Rotation(ROT_Y, (fAngle + D3DXToRadian(0.f)));
			vPos += vLook * 1.5f;
			break;

		case SkillDir::DOWN:
			m_pTransformCom-&gt;Rotation(ROT_Y, (fAngle + D3DXToRadian(180.f)));
			vPos -= vLook * 1.5f;
			break;
	}

	m_pTransformCom-&gt;Set_Pos(vPos.x, vPos.y, vPos.z);
	m_pTransformCom-&gt;Update_Component(0.f);

	srand((unsigned)time(NULL));
	m_bRight = (_bool)(rand() % 2);
}

void CWindSlash::Attack_Routine(CUnit* Target)
{
// �ش� ���Ͱ� �����̰� �Կ��� �ִ��� üũ
//if (Is_In_DelayList(Target-&gt;Get_Tag()))
//	return;

	//_vec3 vSkillUp{};
	//m_pTransformCom-&gt;Get_Info(INFO_UP, &amp;vSkillUp);

	//_vec3 vCenterPos{};
	//m_pTransformCom-&gt;Get_Info(INFO_POS, &amp;vCenterPos);
	//Target-&gt;Take_Attack(5, 0.3f, vSkillUp, 1, 50, vCenterPos, PROPERTY::AIR, 0.5f);
	//static_cast&lt;CPlayer*&gt;(Engine::Get_Player())-&gt;Add_Mana();
	//
	//m_DelayList.push_back({ Target-&gt;Get_Tag(), 0.f });
}

CWindSlash* CWindSlash::Create(LPDIRECT3DDEVICE9 pGraphicDevice) {
CWindSlash* pInstance = new CWindSlash(pGraphicDevice);

	if (FAILED(pInstance-&gt;Ready_GameObject())) {
		MSG_BOX(&quot;WindSlash Create Failed&quot;);
		Engine::Safe_Release(pInstance);
	}

	return pInstance;
}

HRESULT CWindSlash::Add_Component() {
CComponent* pComponent = nullptr;

	pComponent = m_pBufferCom = dynamic_cast&lt;CRcTex*&gt;(Engine::Clone_Proto(L&quot;Proto_RcTex&quot;));
	NULL_CHECK_RETURN(pComponent, E_FAIL);
	m_mapComponent[ID_STATIC].insert({ L&quot;Com_Buffer&quot;, pComponent });

	pComponent = m_pTransformCom = dynamic_cast&lt;CTransform*&gt;(Engine::Clone_Proto(L&quot;Proto_Transform&quot;));
	NULL_CHECK_RETURN(pComponent, E_FAIL);
	m_mapComponent[ID_DYNAMIC].insert({ L&quot;Com_Transform&quot;, pComponent });

	pComponent = m_pTextureCom[0] = dynamic_cast&lt;CTexture*&gt;(Engine::Clone_Proto(L&quot;Proto_Skill_WindSlash_Left&quot;));
	NULL_CHECK_RETURN(pComponent, E_FAIL);
	m_mapComponent[ID_STATIC].insert({ L&quot;Com_Texture_Left&quot;, pComponent });

	pComponent = m_pTextureCom[1] = dynamic_cast&lt;CTexture*&gt;(Engine::Clone_Proto(L&quot;Proto_Skill_WindSlash_Right&quot;));
	NULL_CHECK_RETURN(pComponent, E_FAIL);
	m_mapComponent[ID_STATIC].insert({ L&quot;Com_Texture_Right&quot;, pComponent });

	pComponent = m_pCollider = dynamic_cast&lt;CCollider*&gt;(Engine::Clone_Proto(L&quot;Proto_Collider&quot;));
	NULL_CHECK_RETURN(pComponent, E_FAIL);
	m_mapComponent[ID_STATIC].insert({ L&quot;Com_Collider&quot;, pComponent });

	return S_OK;
}

void CWindSlash::Move_Frame(const _float&amp; fTimeDelta) {
if (m_tFrame.fChangeSec &lt; m_tFrame.fTimeSum &amp;&amp; m_tFrame.fChangeSec != 0.f) {
++m_tFrame.iFrameStart;
m_tFrame.fTimeSum = 0.f;
}
else { m_tFrame.fTimeSum += fTimeDelta; }

	if (m_tFrame.iFrameStart &gt; m_tFrame.iFrameEnd) { m_bDead = true; }
}

void CWindSlash::Free() {
Engine::CSkill::Free();
}
</code></pre>
</details><h2 id="ui---상태창">UI - 상태창</h2>
<p>상태창은 퀵슬롯·스킬 아이콘·쿨다운·체력/마나 게이지·초상화·코인과, 최종 보스전의 보스 체력·보호막 바를 렌더링합니다.</p>
<details class="code-block">
<summary>Status.h <span class="file-badge">상태창 UI 클래스</span></summary><pre><code class="language-cpp">#pragma once
#include &quot;UI.h&quot;

BEGIN(Engine)
class CTestUIBuffer;
class CTransform;
class CTexture;
class CFanBuffer;
END

class CStatus : public CUI
{
private:
explicit CStatus(LPDIRECT3DDEVICE9 pGraphicDev);
virtual ~CStatus() {}

public:
virtual HRESULT			Ready_GameObject();
virtual void			Update_UI(const _float&amp; fTimeDelta) override;
virtual void			Late_Update_UI(const _float&amp; fTimeDelta) override;
virtual void			Render_UI() override;

public:
static CStatus*			Create(LPDIRECT3DDEVICE9 pGraphicDev);

private:
HRESULT					Add_Component();
void					Update_Guage();

private:
virtual void			Free();

private:
// 공통 버퍼
Engine::CTestUIBuffer*	m_pBuffer = nullptr;
Engine::CFanBuffer* m_pFan = nullptr;
// 퀵슬롯
Engine::CTransform*		m_pTransform_QuickSlot = nullptr;
Engine::CTexture*		m_pTexture_QuickSlot = nullptr;
Engine::CTransform*		m_pTransform_Key[5] = {};
Engine::CTexture*		m_pTexture_Key[5] = {};
// 스킬 쿨타임
Engine::CTransform*		m_pTransform_Cooldown[5] = {};
Engine::CTexture*		m_pTexture_Cooldown = nullptr;
// 스킬 아이콘
Engine::CTransform*		m_pTransform_Skill[5] {};
Engine::CTexture*		m_pTexture_Skill = nullptr;
// 게이지 바
Engine::CTransform*		m_pTransform_Gauge[5] {};
Engine::CTexture*		m_pTexture_Gauge[2] {};
// 초상화
Engine::CTransform*		m_pTransform_Portrait = nullptr;
Engine::CTexture*		m_pTexture_Portrait = nullptr;
// 코인
Engine::CTransform*		m_pTransform_Coin[2] {};
Engine::CTexture*		m_pTexture_Coin = nullptr;
// 보스 바
Engine::CTransform*		m_pTransformCom_HpBar[4] {};
Engine::CTexture*		m_pTextureCom_HpBar[4] {};
_float					m_fBackHp = 100.f;
_float					m_fBossBack = 1.f;
};
</code></pre>
</details><p><code>Render_UI</code>는 퀵슬롯에 장착된 스킬을 순회하며 아이콘을 그리고, 슬롯별 쿨다운 비율을 부채꼴 버퍼(<code>CFanBuffer</code>)로 시각화합니다.
쿨다운 중에는 남은 시간도 숫자로 표시합니다.
최종 보스전(<code>SC_BOSS_FINAL</code>)에서는 보스 체력 바와 함께, 한 박자 늦게 줄어드는 뒷 체력 바(<code>m_fBossBack</code>)와 보호막(Shield) 바를 따로 계산해 겹쳐 그립니다.</p>
<details class="code-block">
<summary>Status.cpp — Render_UI <span class="file-badge">퀵슬롯·쿨다운·보스바 렌더</span></summary><pre><code class="language-cpp">void CStatus::Render_UI() {
	if (Engine::Get_Render(CUIMgr::RELIC1) || Engine::Get_Render(CUIMgr::RELIC2) || Engine::Get_Render(CUIMgr::CLOSET))
		return;

	m_pGraphicDev-&gt;SetRenderState(D3DRS_CULLMODE, D3DCULL_NONE);

	// 퀵슬롯 렌더링
	m_pGraphicDev-&gt;SetTransform(D3DTS_WORLD, m_pTransform_QuickSlot-&gt;Get_WorldMatrix());
	m_pTexture_QuickSlot-&gt;Render_Texture(0);
	m_pBuffer-&gt;Render_Buffer();

	// 스킬 아이콘 렌더링
	Engine::SKILL* pSkill = (static_cast&lt;CPlayer*&gt;(Engine::Get_Player()))-&gt;Get_pQuickSlot();

	
	for (int i = 0; i &lt; 5; i++)
	{
		if (pSkill[i] == SKILL_NONE)
			continue;

		m_pGraphicDev-&gt;SetTransform(D3DTS_WORLD, m_pTransform_Key[i]-&gt;Get_WorldMatrix());
		m_pTexture_Key[i]-&gt;Render_Texture(0);
		m_pBuffer-&gt;Render_Buffer();

		m_pGraphicDev-&gt;SetTransform(D3DTS_WORLD, m_pTransform_Skill[i]-&gt;Get_WorldMatrix());
		m_pTexture_Skill-&gt;Render_Texture(pSkill[i]);
		m_pBuffer-&gt;Render_Buffer();

		COOLDOWN tCooldown = static_cast&lt;CPlayer*&gt;(Engine::Get_Player())-&gt;Get_Cooldown((CPlayer::QUICKSLOT)i);

		m_pGraphicDev-&gt;SetTransform(D3DTS_WORLD, m_pTransform_Cooldown[i]-&gt;Get_WorldMatrix());
		m_pTexture_Cooldown-&gt;Render_Texture(0);
		m_pFan-&gt;Render_Buffer(1.f - (tCooldown.fTimeSum / tCooldown.fCooldown));

		if (!(Engine::Get_SceneID() == SC_FINAL_ROOM &amp;&amp; Engine::Get_PrevSceneID() == SC_FINAL_ROOM &amp;&amp; Engine::Get_Render(CUIMgr::FINAL_BOSS)) &amp;&amp;
			!(Engine::Get_SceneID() == SC_BOSS_FINAL &amp;&amp; Engine::Get_Render(CUIMgr::FINAL_BOSS)) &amp;&amp;
			!Engine::Get_Render(CUIMgr::GAMECLEAR) &amp;&amp; !Engine::Get_Render(CUIMgr::FIRE_BOSS) &amp;&amp;
			!Engine::Get_Render(CUIMgr::ICE_BOSS) &amp;&amp;
			!(Engine::Get_SceneID() == SC_ENDING &amp;&amp; Engine::Get_Render(CUIMgr::ENDING_BOSS)) &amp;&amp;
			!(Engine::Get_SceneID() == SC_ENDING &amp;&amp; Engine::Is_ActiveUI()) &amp;&amp;
			!Engine::Get_Render(CUIMgr::SKILL_BOOK2) &amp;&amp; !Engine::Get_Render(CUIMgr::INFO))
		{
			if (tCooldown.fTimeSum &lt; tCooldown.fCooldown) 
			{
				TCHAR pText[256] = L&quot;&quot;;
				swprintf_s(pText, 256, L&quot;%.1f&quot;, (tCooldown.fCooldown - tCooldown.fTimeSum));
				Engine::Render_Font_Center(L&quot;Font_SoyaPixel&quot;, pText, &amp;_vec2((115.f + (i * 99.f)), 1105.f), D3DXCOLOR(1.f, 1.f, 1.f, 1.f));
			}
		}
	}

	// 체력 게이지
	m_pGraphicDev-&gt;SetTransform(D3DTS_WORLD, m_pTransform_Gauge[4]-&gt;Get_WorldMatrix());
	m_pTexture_Gauge[1]-&gt;Render_Texture(1);
	m_pBuffer-&gt;Render_Buffer();

	m_pGraphicDev-&gt;SetTransform(D3DTS_WORLD, m_pTransform_Gauge[1]-&gt;Get_WorldMatrix());
	m_pTexture_Gauge[1]-&gt;Render_Texture(0);
	m_pBuffer-&gt;Render_Buffer();

	// 마나 게이지
	m_pGraphicDev-&gt;SetTransform(D3DTS_WORLD, m_pTransform_Gauge[2]-&gt;Get_WorldMatrix());
	m_pTexture_Gauge[1]-&gt;Render_Texture(2);
	m_pBuffer-&gt;Render_Buffer();

	// 게이지 렌더링
	m_pGraphicDev-&gt;SetTransform(D3DTS_WORLD, m_pTransform_Gauge[0]-&gt;Get_WorldMatrix());
	m_pTexture_Gauge[0]-&gt;Render_Texture(0);
	m_pBuffer-&gt;Render_Buffer();

	// 초상화 렌더링
	m_pGraphicDev-&gt;SetTransform(D3DTS_WORLD, m_pTransform_Portrait-&gt;Get_WorldMatrix());
	m_pTexture_Portrait-&gt;Render_Texture(static_cast&lt;CPlayer*&gt;(Engine::Get_Player())-&gt;Get_Hood());
	m_pBuffer-&gt;Render_Buffer();

	TCHAR pText[256] = L&quot;&quot;;
	CPlayer* pPlayer = static_cast&lt;CPlayer*&gt;(Engine::Get_Player());

	// 체력 텍스트
	if (!Engine::Get_Render(CUIMgr::SKILL_BOOK2) &amp;&amp; !Engine::Get_Render(CUIMgr::INFO) &amp;&amp; !Engine::Get_Render(CUIMgr::GAMECLEAR) &amp;&amp; !(Engine::Get_SceneID() == SC_ENDING &amp;&amp; !Engine::Get_Render(CUIMgr::ENDING_BOSS) &amp;&amp; Engine::Is_ActiveUI())) {
		swprintf_s(pText, 256, L&quot;%d/%d&quot;, pPlayer-&gt;Get_CurHealth(), pPlayer-&gt;Get_MaxHealth());
		m_pGraphicDev-&gt;SetTransform(D3DTS_WORLD, m_pTransform_Gauge[3]-&gt;Get_WorldMatrix());
		Engine::Render_Font_Center(L&quot;Font_SoyaPixel&quot;, pText, &amp;_vec2(320.f - 2.f, 55.f), D3DXCOLOR(0.f, 0.f, 0.f, 1.f));
		Engine::Render_Font_Center(L&quot;Font_SoyaPixel&quot;, pText, &amp;_vec2(320.f + 2.f, 55.f), D3DXCOLOR(0.f, 0.f, 0.f, 1.f));
		Engine::Render_Font_Center(L&quot;Font_SoyaPixel&quot;, pText, &amp;_vec2(320.f, 55.f - 2.f), D3DXCOLOR(0.f, 0.f, 0.f, 1.f));
		Engine::Render_Font_Center(L&quot;Font_SoyaPixel&quot;, pText, &amp;_vec2(320.f, 55.f + 2.f), D3DXCOLOR(0.f, 0.f, 0.f, 1.f));
		Engine::Render_Font_Center(L&quot;Font_SoyaPixel&quot;, pText, &amp;_vec2(320.f, 55.f), D3DXCOLOR(1.f, 1.f, 1.f, 1.f));
	}

	// 코인 렌더링
	m_pGraphicDev-&gt;SetTransform(D3DTS_WORLD, m_pTransform_Coin[0]-&gt;Get_WorldMatrix());
	m_pTexture_Coin-&gt;Render_Texture(0);
	m_pBuffer-&gt;Render_Buffer();

	// 코인 텍스트
	if (!Engine::Get_Render(CUIMgr::SKILL_BOOK2) &amp;&amp; !Engine::Get_Render(CUIMgr::INFO) &amp;&amp; !((Engine::Get_SceneID() == SC_FINAL_ROOM || Engine::Get_SceneID() == SC_BOSS_FINAL) &amp;&amp; Engine::Get_Render(CUIMgr::FINAL_BOSS)) &amp;&amp; !Engine::Get_Render(CUIMgr::GAMECLEAR) &amp;&amp; 
		!Engine::Get_Render(CUIMgr::FIRE_BOSS) &amp;&amp; !Engine::Get_Render(CUIMgr::ICE_BOSS) &amp;&amp; !(Engine::Get_SceneID() == SC_ENDING &amp;&amp; Engine::Get_Render(CUIMgr::ENDING_BOSS)) &amp;&amp; !(Engine::Get_SceneID() == SC_ENDING &amp;&amp; Engine::Is_ActiveUI())) {
		swprintf_s(pText, 256, L&quot;%d&quot;, pPlayer-&gt;Get_Money());
		m_pGraphicDev-&gt;SetTransform(D3DTS_WORLD, m_pTransform_Coin[1]-&gt;Get_WorldMatrix());
		Engine::Render_Font(L&quot;Font_SoyaPixel_Large&quot;, pText, &amp;_vec2(420.f - 1.f, 544.f), D3DXCOLOR(0.f, 0.f, 0.f, 1.f));
		Engine::Render_Font(L&quot;Font_SoyaPixel_Large&quot;, pText, &amp;_vec2(420.f + 1.f, 544.f), D3DXCOLOR(0.f, 0.f, 0.f, 1.f));
		Engine::Render_Font(L&quot;Font_SoyaPixel_Large&quot;, pText, &amp;_vec2(420.f, 544.f - 1.f), D3DXCOLOR(0.f, 0.f, 0.f, 1.f));
		Engine::Render_Font(L&quot;Font_SoyaPixel_Large&quot;, pText, &amp;_vec2(420.f, 544.f + 1.f), D3DXCOLOR(0.f, 0.f, 0.f, 1.f));
		Engine::Render_Font(L&quot;Font_SoyaPixel_Large&quot;, pText, &amp;_vec2(420.f, 544.f), D3DXCOLOR(1.f, 1.f, 1.f, 1.f));
	}

	// SceneID 와 PrevSceneID가 같으면 씬 이동이 완전히 끝난 상태
	if (Engine::Get_SceneID() == SC_BOSS_FINAL &amp;&amp; Engine::Get_PrevSceneID() == SC_BOSS_FINAL) {
		if (static_cast&lt;CFinalBoss*&gt;(Engine::Get_Scene())-&gt;Get_Boss()) {
			// HpBar BackGround
			m_pGraphicDev-&gt;SetTransform(D3DTS_WORLD, m_pTransformCom_HpBar[0]-&gt;Get_WorldMatrix());
			m_pTextureCom_HpBar[0]-&gt;Render_Texture(0);
			m_pBuffer-&gt;Render_Buffer();

			// Hp Back 비율 계산
			m_pTransformCom_HpBar[3]-&gt;Set_Scale((204.f * m_fBossBack), 16.f, 1.f);
			m_pTransformCom_HpBar[3]-&gt;Set_Pos((-102.f + (102.f * m_fBossBack)), 248.f, 0.009f);
			m_pTransformCom_HpBar[3]-&gt;Update_Component(0.f);

			// Hp Back
			m_pGraphicDev-&gt;SetTransform(D3DTS_WORLD, m_pTransformCom_HpBar[3]-&gt;Get_WorldMatrix());
			m_pTextureCom_HpBar[3]-&gt;Render_Texture(0);
			m_pBuffer-&gt;Render_Buffer();

			// Hp Guage 비율 계산
			_float fPercent = static_cast&lt;CFinalBoss*&gt;(Engine::Get_Scene())-&gt;Get_Boss()-&gt;Get_CurHealth() / (_float)(static_cast&lt;CFinalBoss*&gt;(Engine::Get_Scene())-&gt;Get_Boss()-&gt;Get_MaxHealth());

			// 비율에 따른 위치값과 가로 길이 설정
			m_pTransformCom_HpBar[1]-&gt;Set_Scale((204.f * fPercent), 16.f, 1.f);
			m_pTransformCom_HpBar[1]-&gt;Set_Pos((-102.f + (102.f * fPercent)), 248.f, 0.009f);
			m_pTransformCom_HpBar[1]-&gt;Update_Component(0.f);

			// Hp Guage
			m_pGraphicDev-&gt;SetTransform(D3DTS_WORLD, m_pTransformCom_HpBar[1]-&gt;Get_WorldMatrix());
			m_pTextureCom_HpBar[1]-&gt;Render_Texture(0);
			m_pBuffer-&gt;Render_Buffer();
			
			// Shield Guage 비율 계산
			fPercent = static_cast&lt;CMasterSura*&gt;(static_cast&lt;CFinalBoss*&gt;(Engine::Get_Scene())-&gt;Get_Boss())-&gt;Get_Shield() / (_float)(static_cast&lt;CMasterSura*&gt;(static_cast&lt;CFinalBoss*&gt;(Engine::Get_Scene())-&gt;Get_Boss())-&gt;Get_MaxShield());

			if (fPercent &gt; 0.f) {
				// 비율에 따른 위치값과 가로 길이 설정
				m_pTransformCom_HpBar[2]-&gt;Set_Scale((204.f * fPercent), 16.f, 1.f);
				m_pTransformCom_HpBar[2]-&gt;Set_Pos((-102.f + (102.f * fPercent)), 248.f, 0.009f);
				m_pTransformCom_HpBar[2]-&gt;Update_Component(0.f);

				// Shield Guage Render
				m_pGraphicDev-&gt;SetTransform(D3DTS_WORLD, m_pTransformCom_HpBar[2]-&gt;Get_WorldMatrix());
				m_pTextureCom_HpBar[2]-&gt;Render_Texture(0);
				m_pBuffer-&gt;Render_Buffer();
			}

			// 몬스터 이름 출력
			m_pGraphicDev-&gt;SetTransform(D3DTS_WORLD, m_pTransform_Coin[1]-&gt;Get_WorldMatrix());
			Engine::Render_Font_Center(L&quot;Font_Lato&quot;, L&quot;마스터 수라&quot;, &amp;_vec2(800.f, 60.f), D3DXCOLOR(1.f, 1.f, 1.f, 1.f));
		}
	}

	m_pGraphicDev-&gt;SetRenderState(D3DRS_CULLMODE, D3DCULL_CCW);
}
</code></pre>
</details><p><code>Update_Guage</code>는 체력·마나 게이지의 스케일과 위치를 현재 비율에 맞춰 실시간으로 갱신합니다.
플레이어가 피해를 입으면 실제 체력 바는 바로 줄어들지만, 뒷 체력 바(<code>m_fBackHp</code>)는 감소 폭에 따라 단계적으로 천천히 따라오게 해 피격 연출을 강조했습니다.
보스 체력 바에도 같은 지연 감소 로직을 적용했습니다.</p>
<details class="code-block">
<summary>Status.cpp — Update_Guage <span class="file-badge">게이지 비율·지연 감소</span></summary><pre><code class="language-cpp">void CStatus::Update_Guage() {
	_vec3 vPos { 0.f, 0.f, 0.f }, vSize { 0.f, 0.f, 0.f };

	_int iMaxHp = static_cast&lt;CPlayer*&gt;(Engine::Get_Player())-&gt;Get_MaxHealth();
	_int iCurHp = static_cast&lt;CPlayer*&gt;(Engine::Get_Player())-&gt;Get_CurHealth();
	_float fHpPercent = (_float)iCurHp / (_float)iMaxHp;

	m_pTransform_Gauge[1]-&gt;Set_Scale((148.f * fHpPercent), 20.f, 0.f);
	vPos = Engine::CPipeline::Calc_PhotoShop_To_Pos((148.f * fHpPercent), 20.f, 79.f, 26.f);
	m_pTransform_Gauge[1]-&gt;Set_Pos(vPos.x, vPos.y, 0.089f);

	_float fBackHpPercent = m_fBackHp * 0.01f;

	if (fBackHpPercent &gt; fHpPercent) {
		if (fBackHpPercent - fHpPercent &gt;= 0.05f) {
			if (fBackHpPercent - fHpPercent &gt;= 0.1f) {
				if (fBackHpPercent - fHpPercent &gt;= 0.2f) {
					if (fBackHpPercent - fHpPercent &gt;= 0.4f) {
						m_fBackHp -= 1.f;
					}
					else { m_fBackHp -= 0.8f; }
				}
				else { m_fBackHp -= 0.4f; }
			}
			else { m_fBackHp -= 0.2f; }
		}
		else { m_fBackHp -= 0.1f; }
	}
	else if (fBackHpPercent &lt; fHpPercent) { m_fBackHp = fHpPercent * 100.f; }


	// BossHp
	if (Engine::Get_SceneID() == SC_BOSS_FINAL &amp;&amp; Engine::Get_PrevSceneID() == SC_BOSS_FINAL) {
		if (static_cast&lt;CFinalBoss*&gt;(Engine::Get_Scene())-&gt;Get_Boss()) {
			_float fPercent = static_cast&lt;CFinalBoss*&gt;(Engine::Get_Scene())-&gt;Get_Boss()-&gt;Get_CurHealth() / (_float)(static_cast&lt;CFinalBoss*&gt;(Engine::Get_Scene())-&gt;Get_Boss()-&gt;Get_MaxHealth());

			if (m_fBossBack &gt; fPercent) {
				if (m_fBossBack - fPercent &gt;= 0.05f) {
					if (m_fBossBack - fPercent &gt;= 0.1f) {
						if (m_fBossBack - fPercent &gt;= 0.2f) {
							if (m_fBossBack - fPercent &gt;= 0.4f) { m_fBossBack -= 0.008f; }
							else { m_fBossBack -= 0.004f; }
						}
						else { m_fBossBack -= 0.002f; }
					}
					else { m_fBossBack -= 0.001f; }
				}
				else { m_fBossBack -= 0.0005f; }
			}
			else if (m_fBossBack &lt; fPercent) { m_fBossBack = fPercent; }
		}
	}

	m_pTransform_Gauge[4]-&gt;Set_Scale((148.f * fBackHpPercent), 20.f, 0.f);
	vPos = Engine::CPipeline::Calc_PhotoShop_To_Pos((148.f * fBackHpPercent), 20.f, 79.f, 26.f);
	m_pTransform_Gauge[4]-&gt;Set_Pos(vPos.x, vPos.y, 0.089f);

	// Mana
	_int iMaxMana = static_cast&lt;CPlayer*&gt;(Engine::Get_Player())-&gt;Get_MaxMana();
	_int iCurMana = static_cast&lt;CPlayer*&gt;(Engine::Get_Player())-&gt;Get_CurMana();
	_float fManaPercent = (_float)iCurMana / (_float)iMaxMana;

	m_pTransform_Gauge[2]-&gt;Set_Scale((117.f * fManaPercent), 10.f, 0.f);
	vPos = Engine::CPipeline::Calc_PhotoShop_To_Pos((117.f * fManaPercent), 10.f, 80.f, 52.f);
	m_pTransform_Gauge[2]-&gt;Set_Pos(vPos.x, vPos.y, 0.089f);

	m_pTransform_Gauge[1]-&gt;Update_Component(0.f);
	m_pTransform_Gauge[2]-&gt;Update_Component(0.f);
	m_pTransform_Gauge[4]-&gt;Update_Component(0.f);
}
</code></pre>
</details><h2 id="최종-보스---master-sura">최종 보스 - Master Sura</h2>
<p>최종 보스 Master Sura는 골렘을 부리는 0페이즈와 후드를 벗고 직접 싸우는 1페이즈로 나뉩니다.
페이즈마다 패턴 목록을 벡터로 관리하며, 목록을 무작위로 섞은 뒤(<code>Swap_Phase*_Pattern</code>) 순서대로 시전합니다.
피격 시 체력보다 보호막(Shield)을 먼저 소모하고, 패턴을 쓸 때마다 체력에 비례해 보호막을 회복(<code>AddShieldFromHealthPercentage</code>)해 장기전을 유도합니다.</p>
<details class="code-block">
<summary>MasterSura.h <span class="file-badge">최종 보스 클래스 구조</span></summary><pre><code class="language-cpp">#pragma once
#include &quot;Unit.h&quot;

class CMasterSura : public Engine::CUnit {
public:
enum GOLEMMOTION { GOLEM_BEGIN = -1, GOLEM_IDLE, GOLEM_PILLAR, GOLEM_ORB, GOLEM_COIL, GOLEM_BEAM, GOLEM_BALL, GOLEM_END };
enum HOOD { HOOD_BEGIN = -1, HOOD_ENABLE, HOOD_DISABLE, HOOD_END };
enum MOTION { MOTION_BEGIN = -1, MOTION_IDLE, MOTION_HOOD, MOTION_BOMBING, MOTION_SHOCKNOVA, MOTION_LASER, MOTION_METEOR,
MOTION_UP, MOTION_DOWN, MOTION_LEFT, MOTION_RIGHT, MOTION_SMASH,
MOTION_DASH_UP, MOTION_DASH_DOWN, MOTION_DASH_LEFT, MOTION_DASH_RIGHT,
MOTION_DEAD, MOTION_END };

private:
explicit CMasterSura(LPDIRECT3DDEVICE9 pGraphicDevice);
virtual ~CMasterSura() {}

public:
virtual HRESULT			Ready_GameObject();
virtual _int			Update_GameObject(const _float&amp; fTimeDelta);
virtual void			LateUpdate_GameObject(const _float&amp; fTimeDelta);
virtual void			Render_GameObject();
virtual CTransform*		Get_Transform_Component() { return m_pTransformCom; }

public:
static CMasterSura*		Create(LPDIRECT3DDEVICE9 pGraphicDev);

public:
_int					Get_MaxShield() { return m_iMaxShield; }
_int					Get_Shield() { return m_iShield; }

public:
void					Set_Shield(const _int&amp; iShield) { m_iMaxShield = iShield; m_iShield = iShield; }
void					Add_Shield(const _uint&amp; iShield) { m_iMaxShield += iShield; m_iShield += iShield; }
void					AddShieldFromHealthPercentage(const _float&amp; iPercent) { m_iMaxShield += (_int)(m_iMaxHp * (iPercent * 0.01f)); m_iShield += (_int)(m_iMaxHp * (iPercent * 0.01f)); }
void					Next_Phase();

private:
HRESULT					Add_Component();
HRESULT					Setting_Default();
void					Move_Frame(const _float&amp; fTimeDelta);
void					Change_State();
void					Change_Golem();
void					Move_Golem(const _float&amp; fTimeDelta);
_int					Check_Phase();
void					Phase_Pattern(const _float&amp; fTimeDelta);
void					Check_Smash();
void					Debug_Key();
void					Calc_Distance();
void					Dash(const _float&amp; fTimeDelta);

private:
void					Swap_Phase0_Pattern();
void					Swap_Phase1_Pattern();
void					Pattern_Bombing();
void					Pattern_MortalCoil();
void					Pattern_ShockNova();
void					Pattern_Laser();
void					Pattern_MiniLaser();
void					Pattern_RockSmash();
void					Pattern_Dash();
void					Make_Meteor(const _float&amp; fTimeDelta);

private:
virtual void			Free();
virtual void			After_Hit(const _bool&amp; isCri, const _int&amp; Damage, const DAMAGETYPE&amp; damagetype, const _vec3&amp; vInverseDir);

private:
Engine::CTexture*		m_pTextureCom[HOOD_END][MOTION_END] = {};
Engine::CTexture*		m_pTextureCom_Golem[GOLEM_END] = {};
Engine::CTransform*		m_pTransformCom_Golem = nullptr;

	GOLEMMOTION				m_ePrevGolemMotion = GOLEM_IDLE;
	GOLEMMOTION				m_eGolemMotion = GOLEM_IDLE;
	MOTION					m_ePrevMotion = MOTION_IDLE;
	MOTION					m_eMotion = MOTION_IDLE;
	HOOD					m_eHood = HOOD_DISABLE;

	FRAME					m_tFrame[2] = {};

	_bool					m_bPattern_Golem[GOLEM_END] = {};
	_bool					m_bPattern[MOTION_END] = {};
	_bool					m_bNextPhase = false;
	_bool					m_bPhase0 = false;
	_bool					m_bPhase1 = false;
	_bool					m_bPhase0_UI = false;
	_bool					m_bGolem = true;
	_bool					m_bSmash = false;
	_bool					m_bDash = false;

	_float					m_fDistance = 0.f;
	_float					m_fMakeMeteorTimer = 0.f;

	_int					m_iNowMeteorNumber = 0;
	_int					m_iMaxShield = 0;
	_int					m_iShield = 0;
	_int					m_iCurPhase = 0;
	_int					m_iSmash = 0;
	_int					m_iDashMax = 0;
	_int					m_iDashCnt = 0;

	_vec3					m_vDash = { 0.f, 0.f, 0.f };

	FRAME					m_tPatternFrame = { 0, 0, 0.f, 0.f };

	vector&lt;GOLEMMOTION&gt;		m_vecGolemMotion;
	vector&lt;MOTION&gt;			m_vecMotion;
};
</code></pre>
</details><p><code>Update_GameObject</code>는 매 프레임 페이즈 전환 검사(<code>Check_Phase</code>), 골렘 이동, 패턴 진행(<code>Phase_Pattern</code>), 대시·강타·메테오 처리를 차례로 호출합니다.
<code>Check_Phase</code>는 0페이즈가 끝나면 후드 모션으로, 1페이즈가 끝나면 사망 모션으로 전환합니다.
<code>Phase_Pattern</code>은 현재 페이즈에 맞는 골렘 또는 보스 본체의 모션 목록에서 타이머에 맞춰 패턴을 하나씩 꺼내 시전하고, 목록을 다 쓰면 다시 섞습니다.
<code>Pattern_Bombing</code>은 페이즈마다 폭격 패턴을 다르게 펼칩니다. 0페이즈에서는 플레이어 방향으로 한 줄, 1페이즈에서는 세 줄을 시간차를 두고 깔아 회피 난이도를 높입니다.</p>
<details class="code-block">
<summary>MasterSura.cpp — Update / Check_Phase / Phase_Pattern / Pattern_Bombing <span class="file-badge">페이즈 전환·패턴 시전</span></summary><pre><code class="language-cpp">_int CMasterSura::Update_GameObject(const _float&amp; fTimeDelta) {
	if (Check_Phase()) { Engine::Active_UI(CUIMgr::GAMECLEAR); return OBJ_DEAD; }

	Engine::Add_RenderGroup(RENDER_ALPHA, this);

	if (m_bGolem) { m_pCollider-&gt;Set_Default_Unit(m_pTransformCom, 4.f); }
	else { m_pCollider-&gt;Set_Default_Unit(m_pTransformCom, 2.f); }

	m_pTransformCom-&gt;Rotation_To_Player();
	m_pTransformCom_Golem-&gt;Rotation_To_Player();
	m_pTransformCom-&gt;Get_Info(INFO_POS, &amp;m_vPrePosition);

	Move_Golem(fTimeDelta);
	Debug_Key();
	Phase_Pattern(fTimeDelta);
	Check_Smash();
	Dash(fTimeDelta);
	Check_Skill_Timer(fTimeDelta);
	Make_Meteor(fTimeDelta);

	return Engine::CUnit::Update_GameObject(fTimeDelta);
}

_int CMasterSura::Check_Phase() {
if (!m_bNextPhase) { return OBJ_NOEVENT; }

	if (m_bPhase0) {
		m_bPhase0 = false;
		m_eMotion = MOTION_HOOD;
	}
	else if (m_bPhase1) {
		m_bPhase1 = false;
		m_eMotion = MOTION_DEAD;
	}

	if (m_eHood == HOOD_ENABLE &amp;&amp; m_eMotion == MOTION_DEAD &amp;&amp; m_tFrame[0].fChangeSec &gt;= m_tFrame[0].fTimeSum &amp;&amp; m_tFrame[0].iFrameStart == m_tFrame[0].iFrameEnd) {
		static_cast&lt;CFinalBoss*&gt;(Engine::Get_Scene())-&gt;Null_Boss();
		CSoundMgr::GetInstance()-&gt;StopSound(SOUND_BGM2);
		return OBJ_DEAD;
	}

	return OBJ_NOEVENT;
}

void CMasterSura::Phase_Pattern(const _float&amp; fTimeDelta) {
if (m_eMotion == MOTION_HOOD || m_eMotion == MOTION_DEAD) { return; }

	if (m_iCurPhase == 0) {
		if (m_eGolemMotion == GOLEM_IDLE) { m_tPatternFrame.fTimeSum += fTimeDelta; }

		if (m_tPatternFrame.fTimeSum &gt;= m_tPatternFrame.fChangeSec) {
			m_tPatternFrame.fTimeSum = 0.f;
			m_eGolemMotion = m_vecGolemMotion[m_tPatternFrame.iFrameStart];
			++(m_tPatternFrame.iFrameStart);
		}

		if (m_tPatternFrame.iFrameStart &gt; m_tPatternFrame.iFrameEnd) {
			m_tPatternFrame.iFrameStart = 0;
			Swap_Phase0_Pattern();
		}
	}
	else if (m_iCurPhase == 1) {
		if (m_eMotion == MOTION_IDLE) { m_tPatternFrame.fTimeSum += fTimeDelta; if (m_iDashCnt &lt; m_iDashMax) { Pattern_Dash(); } }

		if (m_tPatternFrame.fTimeSum &gt;= m_tPatternFrame.fChangeSec &amp;&amp; m_iDashCnt == m_iDashMax) {
			m_tPatternFrame.fTimeSum = 0.f;
			m_eMotion = m_vecMotion[m_tPatternFrame.iFrameStart];
			++(m_tPatternFrame.iFrameStart);
			m_iDashCnt = 0;
			m_iDashMax = rand() % 3;
		}

		if (m_tPatternFrame.iFrameStart &gt; m_tPatternFrame.iFrameEnd) {
			m_tPatternFrame.iFrameStart = 0;
			Swap_Phase1_Pattern();
		}
		// �Ÿ��� 20 �̻��� ��� : Dash
		// �Ÿ��� 15 �̻��� ��� : Dash, RockSmash, Bombing, MiniLaser
		// �Ÿ��� 10 �̻��� ��� : Dash, RockSmash, Bombing, MiniLaser
		// �Ÿ���  5 �̻��� ��� : ShockNova, ???
		// �Ÿ���  5 �̸��� ��� : Back Dash, ShockNova
	}
}

void CMasterSura::Pattern_Bombing() {
_vec3 vPos { 0.f, 0.f, 0.f }, vLook { 0.f, 0.f, 1.f }, vTarget { 0.f, 0.f, 0.f }, vPos2 { 0.f, 0.f, 0.f }, vPos3 { 0.f, 0.f, 0.f }, vRight { 1.f, 0.f, 0.f };
m_pTransformCom-&gt;Get_Info(INFO_POS, &amp;vPos);
Engine::Get_Player()-&gt;Get_Transform_Component()-&gt;Get_Info(INFO_POS, &amp;vTarget);

	VEC3NORMAL(&amp;vLook);
	VEC3NORMAL(&amp;vRight);

	_float fAngle(0.f);
	POINT ptBoss { (_long)vPos.x, (_long)vPos.z }, ptPlayer { (_long)vTarget.x, (_long)vTarget.z };
	fAngle = Engine::CPipeline::Calc_Point_Angle(ptPlayer, ptBoss);

	_matrix matRot {};
	D3DXMatrixRotationY(&amp;matRot, -fAngle);
	D3DXVec3TransformNormal(&amp;vLook, &amp;vLook, &amp;matRot);
	D3DXVec3TransformNormal(&amp;vRight, &amp;vRight, &amp;matRot);

	CSkill* pSkill = nullptr;

	if (m_iCurPhase == 0) {
		pSkill = CBombing::Create(m_pGraphicDev);
		NULL_CHECK_RETURN(pSkill, );
		static_cast&lt;CBombing*&gt;(pSkill)-&gt;Set_Pos(vPos.x, 0.01f, vPos.z);
		static_cast&lt;CBombing*&gt;(pSkill)-&gt;Set_StartTime(0.f);
		Engine::Add_MonsterSkill(pSkill);

		for (_uint i = 0; i &lt; 13; ++i) {
			vPos += vLook * 4.f;

			pSkill = CBombing::Create(m_pGraphicDev);
			NULL_CHECK_RETURN(pSkill, );
			static_cast&lt;CBombing*&gt;(pSkill)-&gt;Set_Pos(vPos.x, 0.01f, vPos.z);
			static_cast&lt;CBombing*&gt;(pSkill)-&gt;Set_StartTime(0.1f * (i + 1));
			Engine::Add_MonsterSkill(pSkill);
		}
	}
	else if (m_iCurPhase == 1) {
		vPos -= (vLook * 48.f);
		vPos2 = vPos + (vRight * 4.f);
		vPos3 = vPos - (vRight * 4.f);

		pSkill = CBombing::Create(m_pGraphicDev);
		NULL_CHECK_RETURN(pSkill, );
		static_cast&lt;CBombing*&gt;(pSkill)-&gt;Set_Pos(vPos.x, 0.01f, vPos.z);
		static_cast&lt;CBombing*&gt;(pSkill)-&gt;Set_StartTime(0.f);
		Engine::Add_MonsterSkill(pSkill);

		pSkill = CBombing::Create(m_pGraphicDev);
		NULL_CHECK_RETURN(pSkill, );
		static_cast&lt;CBombing*&gt;(pSkill)-&gt;Set_Pos(vPos2.x, 0.01f, vPos2.z);
		static_cast&lt;CBombing*&gt;(pSkill)-&gt;Set_StartTime(0.f);
		Engine::Add_MonsterSkill(pSkill);

		pSkill = CBombing::Create(m_pGraphicDev);
		NULL_CHECK_RETURN(pSkill, );
		static_cast&lt;CBombing*&gt;(pSkill)-&gt;Set_Pos(vPos3.x, 0.01f, vPos3.z);
		static_cast&lt;CBombing*&gt;(pSkill)-&gt;Set_StartTime(0.f);
		Engine::Add_MonsterSkill(pSkill);

		for (_uint i = 0; i &lt; 24; ++i) {
			vPos += vLook * 4.f;
			vPos2 += vLook * 4.f;
			vPos3 += vLook * 4.f;

			pSkill = CBombing::Create(m_pGraphicDev);
			NULL_CHECK_RETURN(pSkill, );
			static_cast&lt;CBombing*&gt;(pSkill)-&gt;Set_Pos(vPos.x, 0.01f, vPos.z);
			static_cast&lt;CBombing*&gt;(pSkill)-&gt;Set_StartTime(0.05f * (i + 1));
			Engine::Add_MonsterSkill(pSkill);

			pSkill = CBombing::Create(m_pGraphicDev);
			NULL_CHECK_RETURN(pSkill, );
			static_cast&lt;CBombing*&gt;(pSkill)-&gt;Set_Pos(vPos2.x, 0.01f, vPos2.z);
			static_cast&lt;CBombing*&gt;(pSkill)-&gt;Set_StartTime(0.05f * (i + 1));
			Engine::Add_MonsterSkill(pSkill);

			pSkill = CBombing::Create(m_pGraphicDev);
			NULL_CHECK_RETURN(pSkill, );
			static_cast&lt;CBombing*&gt;(pSkill)-&gt;Set_Pos(vPos3.x, 0.01f, vPos3.z);
			static_cast&lt;CBombing*&gt;(pSkill)-&gt;Set_StartTime(0.05f * (i + 1));
			Engine::Add_MonsterSkill(pSkill);
		}
	}

	AddShieldFromHealthPercentage(10.f);
}
</code></pre>
</details>' WHERE path = '/directx/team/wizard_of_legend/' AND html = '' AND version = 1;
INSERT OR IGNORE INTO pages (path, title, source, meta, html, published, sort) VALUES ('/', '홈', '---
title: 홈
author: 이성호
role: 취준생(게임 클라이언트 개발자)
tech: [Java, C, C++, C#, WinAPI, DirectX9, DirectX11, FMOD, HLSL, Unity]
history:
  - { date: "2018.02.09", text: "기장고등학교 졸업" }
  - { date: "2026.02.20", text: "영산대학교 해운대캠퍼스 게임VR학과 졸업" }
  - { date: "2025.07.14 ~", text: "마인크래프트 콘텐츠 개발 팀(Team.Erudites) 개발자"}
---
', '{"title":"홈","role":"취준생(게임 클라이언트 개발자)","author":"이성호","tech":["Java","C","C++","C#","WinAPI","DirectX9","DirectX11","FMOD","HLSL","Unity"],"history":[{"date":"2018.02.09","text":"기장고등학교 졸업"},{"date":"2026.02.20","text":"영산대학교 해운대캠퍼스 게임VR학과 졸업"},{"date":"2025.07.14 ~","text":"마인크래프트 콘텐츠 개발 팀(Team.Erudites) 개발자"}]}', '', 1, 0);
INSERT OR IGNORE INTO pages (path, title, source, meta, html, published, sort) VALUES ('/minecraft/contents/block-hider/', '블럭 숨바꼭질', '---
title: 블럭 숨바꼭질
menu: 블럭숨바꼭질
subtitle: 블록으로 변신해 숨바꼭질하는 콘텐츠
state: Live
team:
  - { name: 파이크, role: "Lead, Developer" }
credits:
  - { name: 악어, url: "https://www.sooplive.com/station/jdm1197", role: Inspiration }
copyright:
  - { name: Erudites, url: "https://erudites.dev/" }
videos:
  - date: 2026-06-11
    member: 악어, 중력, 너불, 만득, 수닝, 리타, 개리, 치요, 만타
    youtube: -2uGFwVclc4
  - date: 2026-07-08
    member: 악어, 중력, 만득, 수닝, 리타, 개리, 치요, 류키, 요요
    youtube: 77DFONG_pbc
  - date: 2026-08-08
    member: 악어, 중력, 만득, 수닝, 리타, 개리, 김마늘, 치요, 요요
---
', '{"title":"블럭 숨바꼭질","menu":"블럭숨바꼭질","subtitle":"블록으로 변신해 숨바꼭질하는 콘텐츠","state":"Live","team":[{"name":"파이크","role":"Lead, Developer"}],"credits":[{"name":"악어","url":"https://www.sooplive.com/station/jdm1197","role":"Inspiration"}],"copyright":[{"name":"Erudites","url":"https://erudites.dev/"}],"videos":[{"date":"2026-06-11","member":"악어, 중력, 너불, 만득, 수닝, 리타, 개리, 치요, 만타","youtube":"-2uGFwVclc4"},{"date":"2026-07-08","member":"악어, 중력, 만득, 수닝, 리타, 개리, 치요, 류키, 요요","youtube":"77DFONG_pbc"},{"date":"2026-08-08","member":"악어, 중력, 만득, 수닝, 리타, 개리, 김마늘, 치요, 요요"}]}', '', 1, 50);
INSERT OR IGNORE INTO pages (path, title, source, meta, html, published, sort) VALUES ('/minecraft/contents/hardcore-run/', '크로아 놀이터 (하드코어)', '---
title: 크로아 놀이터 (하드코어)
subtitle: 죽으면 초기화되는 하드코어 야생에서 엔더 드래곤 처치를 목표로 하는 콘텐츠
state: Delivered
team:
  - { name: 파이크, role: "Lead, Developer" }
credits:
  - { name: 치요, url: "https://www.sooplive.com/station/chiyo75", role: Client }
copyright:
  - { name: 치요, url: "https://www.sooplive.com/station/chiyo75", role: Client }
  - { name: Erudites, url: "https://erudites.dev/" }
videos:
  - date: 2026-08-01 ~ 2026-08-02
    member: 치요, 김마늘, 류키, 요요
    youtube: 9Nw7Du1lHYE
  - date: 2026-08-14 ~ 2026-08-15
    member: 치요, 김마늘, 류키, 요요
---
', '{"title":"크로아 놀이터 (하드코어)","subtitle":"죽으면 초기화되는 하드코어 야생에서 엔더 드래곤 처치를 목표로 하는 콘텐츠","state":"Delivered","team":[{"name":"파이크","role":"Lead, Developer"}],"credits":[{"name":"치요","url":"https://www.sooplive.com/station/chiyo75","role":"Client"}],"copyright":[{"name":"치요","url":"https://www.sooplive.com/station/chiyo75","role":"Client"},{"name":"Erudites","url":"https://erudites.dev/"}],"videos":[{"date":"2026-08-01 ~ 2026-08-02","member":"치요, 김마늘, 류키, 요요","youtube":"9Nw7Du1lHYE"},{"date":"2026-08-14 ~ 2026-08-15","member":"치요, 김마늘, 류키, 요요"}]}', '', 1, 60);
INSERT OR IGNORE INTO pages (path, title, source, meta, html, published, sort) VALUES ('/minecraft/contents/markov/', 'Escape from Markov', '---
title: Escape from Markov
thumbnail: /media/thumbnails/markov.webp
subtitle: 타르코프를 모티브로 제작한 콘텐츠
state: In-Progress
team:
  - { name: 파이크, role: "Lead, Developer" }
  - { name: 지코아, role: "Balance Designer" }
  - { name: 지나가는 잉여, role: "Builder, Balance Designer" }
  - { name: 시현, role: "Contributor" }
copyright:
  - { name: Erudites, url: "https://erudites.dev/" }
---
', '{"title":"Escape from Markov","subtitle":"타르코프를 모티브로 제작한 콘텐츠","thumbnail":"/media/thumbnails/markov.webp","state":"In-Progress","team":[{"name":"파이크","role":"Lead, Developer"},{"name":"지코아","role":"Balance Designer"},{"name":"지나가는 잉여","role":"Builder, Balance Designer"},{"name":"시현","role":"Contributor"}],"copyright":[{"name":"Erudites","url":"https://erudites.dev/"}]}', '', 1, 70);
INSERT OR IGNORE INTO pages (path, title, source, meta, html, published, sort) VALUES ('/minecraft/mod/cheese-bridge/', 'Cheese Bridge', '---
title: Cheese Bridge
thumbnail: /media/thumbnails/cheese-bridge.webp
subtitle: 치지직·SOOP OpenAPI를 이용한 후원 연동 라이브러리
state: Updating
team:
  - { name: 파이크, role: "Lead, Developer" }
link:
  - { name: Github, url: "https://github.com/Pyke-Lee/cheese-bridge" }
  - { name: Modrinth, url: "https://modrinth.com/mod/cheesebridge" }
copyright:
  - { name: Erudites, url: "https://erudites.dev/" }
---
', '{"title":"Cheese Bridge","subtitle":"치지직·SOOP OpenAPI를 이용한 후원 연동 라이브러리","thumbnail":"/media/thumbnails/cheese-bridge.webp","state":"Updating","team":[{"name":"파이크","role":"Lead, Developer"}],"link":[{"name":"Github","url":"https://github.com/Pyke-Lee/cheese-bridge"},{"name":"Modrinth","url":"https://modrinth.com/mod/cheesebridge"}],"copyright":[{"name":"Erudites","url":"https://erudites.dev/"}]}', '', 1, 80);
INSERT OR IGNORE INTO pages (path, title, source, meta, html, published, sort) VALUES ('/minecraft/mod/displayname/', 'DisplayName', '---
title: DisplayName
thumbnail: /media/thumbnails/displayname.webp
subtitle: 게임 안에서 닉네임을 바꿀 수 있는 모드
state: Updating
team:
  - { name: 파이크, role: "Lead, Developer" }
link:
  - { name: Github, url: "https://github.com/Pyke-Lee/displayname" }
  - { name: Modrinth, url: "https://modrinth.com/mod/displayname" }
copyright:
  - { name: Erudites, url: "https://erudites.dev/" }
---
', '{"title":"DisplayName","subtitle":"게임 안에서 닉네임을 바꿀 수 있는 모드","thumbnail":"/media/thumbnails/displayname.webp","state":"Updating","team":[{"name":"파이크","role":"Lead, Developer"}],"link":[{"name":"Github","url":"https://github.com/Pyke-Lee/displayname"},{"name":"Modrinth","url":"https://modrinth.com/mod/displayname"}],"copyright":[{"name":"Erudites","url":"https://erudites.dev/"}]}', '', 1, 90);
INSERT OR IGNORE INTO pages (path, title, source, meta, html, published, sort) VALUES ('/minecraft/mod/notify/', 'Notify', '---
title: Notify
subtitle: 공지사항·알림·도움 요청 등 서버 관리 기능을 모은 모드
state: Updating
team:
  - { name: 파이크, role: "Lead, Developer" }
link:
  - { name: Github, url: "https://github.com/erudites-dev/Notify" }
  - { name: Modrinth, url: "https://modrinth.com/mod/notify-fabric" }
copyright:
  - { name: Erudites, url: "https://erudites.dev/" }
---
', '{"title":"Notify","subtitle":"공지사항·알림·도움 요청 등 서버 관리 기능을 모은 모드","state":"Updating","team":[{"name":"파이크","role":"Lead, Developer"}],"link":[{"name":"Github","url":"https://github.com/erudites-dev/Notify"},{"name":"Modrinth","url":"https://modrinth.com/mod/notify-fabric"}],"copyright":[{"name":"Erudites","url":"https://erudites.dev/"}]}', '', 1, 100);
INSERT OR IGNORE INTO pages (path, title, source, meta, html, published, sort) VALUES ('/minecraft/server/bongburak/', '봉부락: 제로부터 우주까지', '---
title: ''봉부락: 제로부터 우주까지''
thumbnail: /media/thumbnails/bongburak.webp
subtitle: 테라퍼마 모드를 기반으로 원시 시대에서 출발해 우주(달·화성·금성)를 거쳐 최종 목표인 엔드에 도달하는 하드코어 스트리머 서버
date: 2025-09-20 ~ 2025-10-03
state: Delivered
team:
  - { name: 파이크, role: "Lead, Developer" }
  - { name: 코즈, role: "Developer" }
credits:
  - { name: 남봉, url: "https://chzzk.naver.com/ac6a03808bffbe58b3bfb0e25271836e", role: Client }
  - { name: 치지직, url: "https://chzzk.naver.com/", role: Support }
copyright:
  - { name: 남봉, url: "https://chzzk.naver.com/ac6a03808bffbe58b3bfb0e25271836e", role: Client }
  - { name: Erudites, url: "https://erudites.dev/" }
videos:
  - title: 봉부락? 그게 뭔데
    desc: 남봉 주최, 치지직 지원으로 진행된 스트리머 서버 콘텐츠 영상입니다.
    member: 남봉, 연리, 계춘회, 루루카, 새싹, 오단밍, 이로나묭 치카, 유세라, 쾅준, 너불, 뇨롱이, 밑줄, 설백, 센 카르멘, 씨랙, 아구이뽀, 짜누, 피닉스박, 멋사, 고차비, 김앵고, 도도리코, 만득, 먀뮤뮤, 해마티엘, 콩콩, 댕균, 모라라, 미라이, 뱅, 사모장, 소우릎, 아로, 아카캉, 이쿠롬, 우미네 아코, 장마군, 토종 아오리, 울프, 빅헤드, 백곰파, 모카형, 플라이
    youtube: Yczqylvs-x4
---
', '{"title":"봉부락: 제로부터 우주까지","subtitle":"테라퍼마 모드를 기반으로 원시 시대에서 출발해 우주(달·화성·금성)를 거쳐 최종 목표인 엔드에 도달하는 하드코어 스트리머 서버","thumbnail":"/media/thumbnails/bongburak.webp","date":"2025-09-20 ~ 2025-10-03","state":"Delivered","team":[{"name":"파이크","role":"Lead, Developer"},{"name":"코즈","role":"Developer"}],"credits":[{"name":"남봉","url":"https://chzzk.naver.com/ac6a03808bffbe58b3bfb0e25271836e","role":"Client"},{"name":"치지직","url":"https://chzzk.naver.com/","role":"Support"}],"copyright":[{"name":"남봉","url":"https://chzzk.naver.com/ac6a03808bffbe58b3bfb0e25271836e","role":"Client"},{"name":"Erudites","url":"https://erudites.dev/"}],"videos":[{"title":"봉부락? 그게 뭔데","desc":"남봉 주최, 치지직 지원으로 진행된 스트리머 서버 콘텐츠 영상입니다.","member":"남봉, 연리, 계춘회, 루루카, 새싹, 오단밍, 이로나묭 치카, 유세라, 쾅준, 너불, 뇨롱이, 밑줄, 설백, 센 카르멘, 씨랙, 아구이뽀, 짜누, 피닉스박, 멋사, 고차비, 김앵고, 도도리코, 만득, 먀뮤뮤, 해마티엘, 콩콩, 댕균, 모라라, 미라이, 뱅, 사모장, 소우릎, 아로, 아카캉, 이쿠롬, 우미네 아코, 장마군, 토종 아오리, 울프, 빅헤드, 백곰파, 모카형, 플라이","youtube":"Yczqylvs-x4"}]}', '', 1, 110);
INSERT OR IGNORE INTO pages (path, title, source, meta, html, published, sort) VALUES ('/minecraft/server/deceased-croa/', '디시즈드 크래프트 (크로아)', '---
title: 디시즈드 크래프트 (크로아)
menu: DeceasedCraft (크로아)
thumbnail: /media/thumbnails/deceased-croa.webp
subtitle: DeceasedCraft 모드팩 기반 크로아 내수 서버
date: 2026.06.19 ~ 2026.06.21
state: Delivered
team:
  - { name: 파이크, role: "Lead, Developer" }
credits:
  - { name: 김마늘, url: "https://www.sooplive.com/station/kputmanl98", role: Client }
  - { name: SOOP, url: "https://www.sooplive.com/", role: Support }
link:
  - { name: DeceasedCraft (CurseForge), url: "https://www.curseforge.com/minecraft/modpacks/deceasedcraft" }
copyright:
  - { name: 김마늘, url: "https://www.sooplive.com/station/kputmanl98", role: Client }
  - { name: Erudites, url: "https://erudites.dev/" }
videos:
  - title: 멸망한 세계에서 살아남으면 생기는 일
    desc: 김마늘 주최, SOOP 지원으로 진행된 크로아 내수 서버 콘텐츠 영상입니다.
    member: 김마늘, 치요, 류키, 요요, 만타
    youtube: gStXFjSjHe0
---
', '{"title":"디시즈드 크래프트 (크로아)","menu":"DeceasedCraft (크로아)","subtitle":"DeceasedCraft 모드팩 기반 크로아 내수 서버","thumbnail":"/media/thumbnails/deceased-croa.webp","date":"2026.06.19 ~ 2026.06.21","state":"Delivered","team":[{"name":"파이크","role":"Lead, Developer"}],"credits":[{"name":"김마늘","url":"https://www.sooplive.com/station/kputmanl98","role":"Client"},{"name":"SOOP","url":"https://www.sooplive.com/","role":"Support"}],"link":[{"name":"DeceasedCraft (CurseForge)","url":"https://www.curseforge.com/minecraft/modpacks/deceasedcraft"}],"copyright":[{"name":"김마늘","url":"https://www.sooplive.com/station/kputmanl98","role":"Client"},{"name":"Erudites","url":"https://erudites.dev/"}],"videos":[{"title":"멸망한 세계에서 살아남으면 생기는 일","desc":"김마늘 주최, SOOP 지원으로 진행된 크로아 내수 서버 콘텐츠 영상입니다.","member":"김마늘, 치요, 류키, 요요, 만타","youtube":"gStXFjSjHe0"}]}', '', 1, 120);
INSERT OR IGNORE INTO pages (path, title, source, meta, html, published, sort) VALUES ('/minecraft/server/swamp-valley/', 'Swamp Valley', '---
title: Swamp Valley
thumbnail: /media/thumbnails/swamp-valley.webp
subtitle: "Society: Sunlit Valley 모드팩 기반 늪지대 내수 서버"
date: 2026.09.11 ~ 2026.09.16
state: Delivered
team:
  - { name: 파이크, role: "Lead, Developer" }
  - { name: 지코아, role: "Staff" }
credits:
  - { name: 리타, url: "https://www.sooplive.com/station/030jjj", role: Client }
  - { name: 김마늘, url: "https://www.sooplive.com/station/kputmanl98", role: Client }
link:
  - { name: "Society: Sunlit Valley (CurseForge)", url: "https://www.curseforge.com/minecraft/modpacks/society-sunlit-valley" }
copyright:
  - { name: 리타, url: "https://www.sooplive.com/station/030jjj", role: Client }
  - { name: 김마늘, url: "https://www.sooplive.com/station/kputmanl98", role: Client }
  - { name: Erudites, url: "https://erudites.dev/" }
videos:
  - title: 리타님과 싸웠습니다.
    desc: 스타듀밸리 모드팩 기반 늪지대 내수 서버입니다.
    member: 악어 크루(늪지대, 크로아)
    youtube: BJShJq2xa7g
---
', '{"title":"Swamp Valley","subtitle":"Society: Sunlit Valley 모드팩 기반 늪지대 내수 서버","thumbnail":"/media/thumbnails/swamp-valley.webp","date":"2026.09.11 ~ 2026.09.16","state":"Delivered","team":[{"name":"파이크","role":"Lead, Developer"},{"name":"지코아","role":"Staff"}],"credits":[{"name":"리타","url":"https://www.sooplive.com/station/030jjj","role":"Client"},{"name":"김마늘","url":"https://www.sooplive.com/station/kputmanl98","role":"Client"}],"link":[{"name":"Society: Sunlit Valley (CurseForge)","url":"https://www.curseforge.com/minecraft/modpacks/society-sunlit-valley"}],"copyright":[{"name":"리타","url":"https://www.sooplive.com/station/030jjj","role":"Client"},{"name":"김마늘","url":"https://www.sooplive.com/station/kputmanl98","role":"Client"},{"name":"Erudites","url":"https://erudites.dev/"}],"videos":[{"title":"리타님과 싸웠습니다.","desc":"스타듀밸리 모드팩 기반 늪지대 내수 서버입니다.","member":"악어 크루(늪지대, 크로아)","youtube":"BJShJq2xa7g"}]}', '', 1, 130);
INSERT OR IGNORE INTO pages (path, title, source, meta, html, published, sort) VALUES ('/winapi/personal/dungreed/', 'Dungreed 모작 (WinAPI)', '---
title: Dungreed 모작 (WinAPI)
menu: Dungreed 모작
thumbnail: /media/thumbnails/dungreed.webp
subtitle: C++과 WinAPI만으로 구현한 2D 로그라이크 액션 게임
youtube_id: 0cO1UhW1g5g
period: 2024.04 ~ 2024.05 (약 1개월)
members: 1인 개발
role: 전체 (설계, 구현, 타일 에디터, 사운드)
tech: [C++, WinAPI, FMOD]
github: https://github.com/Pyke-Lee/Jusin-Project/tree/main/3%EA%B0%9C%EC%9B%94/3%EA%B0%9C%EC%9B%94%EC%B0%A8%20API%20%EC%8B%9C%EC%97%B0%ED%9A%8C%20%EB%8D%98%EA%B7%B8%EB%A6%AC%EB%93%9C%20%EB%AA%A8%EC%9E%91
---

## 프로젝트 개요

자주 즐기던 로그라이크 액션 게임 Dungreed를 WinAPI로 모작한 개인 프로젝트입니다.
엔진이나 외부 그래픽 라이브러리 없이 **C++과 WinAPI(GDI)만으로** 게임의 핵심 시스템을 구현하는 것을 목표로 했습니다.

## 아키텍처

각 시스템을 독립된 싱글톤 매니저 클래스로 분리했습니다.

- **ObjMgr** — 오브젝트 생성·소멸·렌더 순서 관리
- **SceneMgr / StageMgr** — 씬 전환(Logo → Menu → Game)과 스테이지 전환(Town → Dungeon F0~F4 → Boss) 분리
- **CollisionMgr / LineMgr** — RECT 기반 충돌과 라인 기반 지형 충돌을 별도로 처리
- **TileMgr** — 타일맵 로드·렌더·컬링, 자체 타일 에디터(Edit 씬) 지원
- **BmpMgr** — 비트맵 리소스 로드 및 더블 버퍼링 렌더
- **SoundMgr** — FMOD 기반 BGM·효과음 관리
- **ScrollMgr** — 카메라 스크롤 및 뷰포트 좌표 변환
- **UIMgr / TextMgr** — HUD, 데미지 텍스트 팝업

오브젝트 생성에는 Abstract Factory 패턴을 사용하고, 게임 루프는 `GetTickCount64` 기반 10ms 고정 타임스텝으로 동작합니다.

모든 게임 오브젝트는 `CObj`를 상속받으며, `CAbstractFactory<T>::Create()`를 통해 타입별 인스턴스를 생성합니다.
팩토리를 템플릿으로 구현했기 때문에, 새 오브젝트 타입을 추가해도 팩토리 코드를 고칠 필요 없이 `CObj`만 상속하면 같은 생성 흐름(`new` → `Initialize()`)을 따릅니다.

<details class="code-block">
<summary>AbstractFactory.h <span class="file-badge">템플릿 팩토리</span></summary>

```cpp
#pragma once
#include "Obj.h"

template<typename T>
class CAbstractFactory {
public:
CAbstractFactory() {}
~CAbstractFactory() {}

public:
static CObj* Create() {
CObj* pObj = new T;
pObj->Initialize();

		return pObj;
	}
};
```

</details>

## 주요 구현 내용

### 플레이어 시스템

이동, 점프, 대시(3회 충전 + 시간 기반 회복), 허기(Food) 시스템을 구현했습니다.
능력치는 분노(공격력)·인내(방어력)·신비·탐욕·집중 5종이며, 캐릭터의 좌우 반전과 무기 조준은 마우스 위치를 따라갑니다.

플레이어 클래스는 `CEntity`를 상속받아 HP·데미지 처리를 공유하면서, 대시 충전·능력치·인벤토리 등 플레이어 고유 시스템을 멤버로 관리합니다.
`Take_Damage`는 `final override`로 선언해 하위 클래스에서 다시 재정의하지 못하게 했고, 능력치는 기본 스탯에 강화 수치를 곱한 값을 더하는 방식으로 계산합니다.

<details class="code-block">
<summary>Player.h <span class="file-badge">플레이어 클래스 구조</span></summary>

```cpp
#pragma once
#include "Entity.h"

#define DEFAULT_PLAYER_HP				100
#define DEFAULT_PLAYER_FOOD				100
#define DEFAULT_PLAYER_DASH_COUNT		3
#define DEFAULT_PLAYER_MOVE_SPEED		6.f
#define DEFAULT_PLAYER_PICKUP_RADIUS	150.f

#define DASH_REGEN_TIME					1500

#define ABILITY_WRATH					2
#define ABILITY_PATIENCE				1
#define ABILITY_MYSTIC					1
#define ABILITY_GREED					2
#define ABILITY_FOCUS					2
#define ABILITY_MAX						20

class CPlayer : public CEntity {
public:
enum STATE { IDLE, WALK, RUN, JUMP, DEAD, END };
enum ABILITY { WRATH, PATIENCE, MYSTIC, GREED, FOCUS, ABILITY_END };

public:
CPlayer() {}
virtual ~CPlayer() { Release(); }

public:
virtual void	Initialize()				override;
virtual int		Update()					override;
virtual void	Late_Update()				override;
virtual void	Render(HDC hDC)				override;
virtual void	Release()					override;
virtual bool	Take_Damage(int _iDmg)	final override;

public:
bool		Get_Down() { return m_bDown; }
bool		Get_Dash() { return m_bDash; }
bool		Get_GodMode() { return m_bGodMode; }
bool		Get_Visible() { return m_bVisible; }
int			Get_Money() { return m_iMoney; }
int			Get_MaxFood() { return m_iMaxFood; }
int			Get_CurFood() { return m_iCurFood; }
int			Get_MaxDash() { return m_iMaxDash; }
int			Get_CurDash() { return m_iDashCount; }
RECT&		Get_HitRect() { return m_tHitRect; }

public:
bool		Get_StatusOpen() { return m_bStatus; }
int			Get_Pow() { return (m_iPow + (m_iWrath * ABILITY_WRATH)); }
int			Get_Defence() { return (m_iDefence + (m_iPatience * ABILITY_PATIENCE)); }
int			Get_Tough() { return m_iTough; }
int			Get_Critical() { return (m_iCritical + (m_iMystic * ABILITY_MYSTIC)); }
int			Get_CriticalDmg() { return (m_iCriticalDmg + (m_iFocus * ABILITY_FOCUS)); }
int			Get_Dodge() { return (m_iDodge + (m_iMystic * ABILITY_MYSTIC)); }
float		Get_AttackSpeed();

public:
int			Get_Level() { return m_iLevel; }
int			Get_Wrath() { return m_iWrath; }
int			Get_Patience() { return m_iPatience; }
int			Get_Mystic() { return m_iMystic; }
int			Get_Greed() { return m_iGreed; }
int			Get_Focus() { return m_iFocus; }
int			Get_AbilityPoint() { return m_iPoint; }

public:
void		Set_Ability(ABILITY eAbility, int iValue);
void		Reset_Ability();

public:
void		Set_StatusOpen() { m_bStatus = !m_bStatus; }
void		Set_Pow(int _iValue) { m_iPow += _iValue; }
void		Set_Defence(int _iValue) { m_iDefence += _iValue; }
void		Set_Tough(int _iValue) { m_iTough += _iValue; }
void		Set_Critical(int _iValue) { m_iCritical += _iValue; }
void		Set_CriticalDmg(int _iValue) { m_iCriticalDmg += _iValue; }
void		Set_Dodge(int _iValue) { m_iDodge += _iValue; }

public:
void		Set_Down() { m_bDown = false; }
void		Set_Money(int _iMoney) { m_iMoney += _iMoney; }
void		Set_MainHand(CObj* pItem) { Safe_Delete(m_pMainHand); m_pMainHand = pItem; }
void		Set_SubHand(CObj* pItem) { Safe_Delete(m_pSubHand); m_pSubHand = pItem; }
void		Set_Visible(bool bCheck) { m_bVisible = bCheck; }
void		Set_KeyLock(bool bCheck) { m_bKeyLock = bCheck; }
void		Set_HitRect(long lLeft, long lTop, long lRight, long lBottom) { m_tHitRect = { lLeft, lTop, lRight, lBottom }; }
void		Set_CurFood(int iFood);

public:
void		Land();
void		Calc_Damage();
void		Reset();

private:
void		Get_Key();
void		Jumping();
void		Dash();
void		Chasing_Mouse();
void		Motion_Change();
void		Fixed_Pos();
void		Find_Item_Radius();
void		Attack();
void		Update_HandPos();

private:
bool		m_bJump = false;
bool		m_bDown = false;
bool		m_bDash = false;
bool		m_bCharge = false;
bool		m_bDoubleJump = false;
bool		m_bAttack = false;
bool		m_bVisible = true;
bool		m_bKeyLock = false;
bool		m_bAttackCheck = false;

	float		m_fFindRadius = DEFAULT_PLAYER_PICKUP_RADIUS;
	float		m_fDashAngle = 0.f;

	int			m_iMaxDash = 3;
	int			m_iDashCount = 3;
	int			m_iMoney = 0;
	int			m_iMaxFood = 0;
	int			m_iCurFood = 0;
	int			m_iMaxDoubleJump = 1;
	int			m_iDoubleJump = 1;
	int			m_iSwing = 0;

	STATE		m_ePrevState = END;
	STATE		m_eCurState = IDLE;

	POINTF		m_ptRightHand = { 0, 0 };
	POINTF		m_ptLeftHand = { 0, 0 };

	DWORD		m_dwPrev = (DWORD)GetTickCount64();
	DWORD		m_dwDash = (DWORD)GetTickCount64();
	DWORD		m_dwTime = (DWORD)GetTickCount64();
	DWORD		m_dwDelay = (DWORD)GetTickCount64();
	DWORD		m_dwDown = (DWORD)GetTickCount64();
	DWORD		m_dwGod = 0;
	DWORD		m_dwSwing = 0;

	CObj*		m_pMainHand = nullptr;
	CObj*		m_pSubHand = nullptr;

	RECT		m_tHitRect { 0, 0, 0, 0 };

	BLENDFUNCTION m_tBf = { AC_SRC_OVER, 0, 255, AC_SRC_ALPHA };

	bool		m_bStatus = false;
	int			m_iPow = 0;
	int			m_iDefence = 0;
	int			m_iTough = 0;
	int			m_iCritical = 0;
	int			m_iCriticalDmg = 50;
	int			m_iDodge = 0;

	int			m_iLevel = 30;
	int			m_iWrath = 0;
	int			m_iPatience = 0;
	int			m_iMystic = 0;
	int			m_iGreed = 0;
	int			m_iFocus = 0;
	int			m_iPoint = 0;
};
```

</details>

### 전투 및 무기

무기는 한손검(Gladius), 양손검(GreatSword), 방패(RoundShield), 총기(Colt) 4종입니다.
타입마다 공격 패턴과 딜레이가 다르고, `PlgBlt` 기반 회전 렌더링으로 무기가 마우스 방향을 향해 회전합니다.
투사체는 무기·몬스터마다 별도의 Bullet 클래스로 구현했습니다.

모든 무기는 `CWeapon`을 상속받으며, `TYPE` 열거형으로 한손(ONE)·양손(TWO)·총기(GUN)를 구분합니다.
`Rotate()`에서 `PlgBlt`에 필요한 세 꼭짓점 좌표(`POINT[3]`)를 삼각함수로 계산하고, 각 무기의 `Render`에서 이 좌표로 회전된 이미지를 출력합니다.

<details class="code-block">
<summary>Weapon.h <span class="file-badge">무기 기반 클래스</span></summary>

```cpp
#pragma once
#include "Item.h"

class CWeapon : public CItem {
public:
enum TYPE { ONE, TWO, GUN, END };

public:
CWeapon() {}
virtual ~CWeapon() {};

public:
virtual void	Initialize()		PURE;
virtual int		Update()			PURE;
virtual void	Late_Update()		PURE;
virtual void	Render(HDC hDC)		PURE;
virtual void	Release()			PURE;
virtual void	PickUp()			PURE;

public:
void			Rotate();

	bool			Get_Equip() { return m_bEquip; }
	void			Set_Equip(bool bCheck) { m_bEquip = bCheck; }
	DWORD			Get_DelayTime() { return m_dwDelayTime; }
	TYPE			Get_WeaponType() { return m_eWeaponType; }
	int				Get_Price() { return m_iPrice; }
	TCHAR*			Get_Name() { return m_pName; }
	void			Set_Price(int iPrice) { m_iPrice = iPrice; }
	bool			Get_Sell() { return m_bSell; }
	void			Set_Sell(bool bCheck) { m_bSell = bCheck; }

protected:
POINT			m_tPoint[3] { {0,0}, {0,0}, {0,0} };
bool			m_bEquip = false;
TYPE			m_eWeaponType = END;
int				m_iPrice = 0;
DWORD			m_dwDelayTime = 0;
bool			m_bSell = true;
bool			m_bInv = false;
TCHAR			m_pName[256] = L"";
};
```

</details>

### 몬스터 및 보스

일반 몬스터 4종(Banshee, RedGiantBat, Minotaur, GiantSkeleton)은 각자 원거리 또는 근거리 공격 패턴을 가지며, 자체 중력·낙하 처리와 타일 충돌 기반 착지 판정이 적용됩니다.

보스 Belial은 손(Hand)을 분리한 다관절 구조에 검 소환(Belial_Sword), 4방향 나선 탄막(Belial_Bullet) 등 여러 패턴을 조합해 구현했습니다.

소환된 검은 플레이어 쪽으로 각도를 맞추다가, `Set_Fire()`가 호출되면 그 각도로 곧게 날아갑니다.
`Rotate()`에서 대각선 길이와 삼각함수로 `POINT[3]`를 계산하는 방식은 무기 회전과 같지만, 여기서는 플레이어 좌표를 실시간으로 추적해 각도를 갱신합니다.

<details class="code-block">
<summary>Belial_Sword.cpp — Rotate <span class="file-badge">보스 검 회전 좌표 계산</span></summary>

```cpp
void CBelial_Sword::Rotate() {
	if (!m_bFire) {
		POINT ptBullet { (LONG)m_tInfo.fX, (LONG)m_tInfo.fY };
		POINT ptPlayer { (LONG)CObjMgr::Get_Instance()->Get_Player()->Get_Collider_Info().fX, (LONG)CObjMgr::Get_Instance()->Get_Player()->Get_Collider_Info().fY };
		m_fAngle = CObjMgr::Get_Instance()->Find_Angle_AtoB(ptPlayer, ptBullet);

		float _fAngle = -m_fAngle - 90.f;

		float fDiagonal = sqrtf(powf((m_tInfo.fCX * 0.5f), 2) + powf((m_tInfo.fCY * 0.5f), 2));

		m_tPoint[0].x = LONG((m_tInfo.fCX * 0.5f) + (fDiagonal * cosf((_fAngle + 225.f) * (PI / 180.f))));
		m_tPoint[0].y = LONG((m_tInfo.fCY * 0.5f) + (fDiagonal * sinf((_fAngle + 225.f) * (PI / 180.f))));

		m_tPoint[1].x = LONG((m_tInfo.fCX * 0.5f) + (fDiagonal * cosf((_fAngle + 315.f) * (PI / 180.f))));
		m_tPoint[1].y = LONG((m_tInfo.fCY * 0.5f) + (fDiagonal * sinf((_fAngle + 315.f) * (PI / 180.f))));

		m_tPoint[2].x = LONG((m_tInfo.fCX * 0.5f) + (fDiagonal * cosf((_fAngle + 135.f) * (PI / 180.f))));
		m_tPoint[2].y = LONG((m_tInfo.fCY * 0.5f) + (fDiagonal * sinf((_fAngle + 135.f) * (PI / 180.f))));
	}
}
```

</details>

탄막은 호출될 때마다 발사 각도를 5도씩 돌리며, 90도 간격으로 4발을 동시에 생성합니다.
`m_bRight` 플래그로 회전 방향을 바꿔 시계/반시계 방향 나선을 만들고, `CAbstractFactory<CBelial_Bullet>::Create()`로 탄막을 생성한 뒤 ObjMgr에 등록합니다.

<details class="code-block">
<summary>Boss_Belial.cpp — Create_Bullet <span class="file-badge">4방향 나선 탄막</span></summary>

```cpp
void CBoss_Belial::Create_Bullet() {
	CSoundMgr::Get_Instance()->PlaySoundW(L"SFX_Belial_Bullet.wav", SOUND_EFFECT, 1.f);

	if (m_bRight) { m_fAngle += 5.f; }
	else { m_fAngle -= 5.f; }

	CObj* pBullet = CAbstractFactory<CBelial_Bullet>::Create();
	pBullet->Set_Pos(m_tInfo.fX, (m_tInfo.fY + 110));
	pBullet->Set_Angle(m_fAngle);
	CObjMgr::Get_Instance()->Add_Object(OBJ_BULLET, pBullet);

	pBullet = CAbstractFactory<CBelial_Bullet>::Create();
	pBullet->Set_Pos(m_tInfo.fX, (m_tInfo.fY + 110));
	pBullet->Set_Angle((m_fAngle + 90.f));
	CObjMgr::Get_Instance()->Add_Object(OBJ_BULLET, pBullet);

	pBullet = CAbstractFactory<CBelial_Bullet>::Create();
	pBullet->Set_Pos(m_tInfo.fX, (m_tInfo.fY + 110));
	pBullet->Set_Angle((m_fAngle + 180.f));
	CObjMgr::Get_Instance()->Add_Object(OBJ_BULLET, pBullet);

	pBullet = CAbstractFactory<CBelial_Bullet>::Create();
	pBullet->Set_Pos(m_tInfo.fX, (m_tInfo.fY + 110));
	pBullet->Set_Angle((m_fAngle + 270.f));
	CObjMgr::Get_Instance()->Add_Object(OBJ_BULLET, pBullet);
}
```

</details>

### 던전 및 스테이지

스테이지는 Town → Dungeon 5개 층(F0~F4) → Boss 순서로 진행됩니다.
StageMgr가 각 층의 인스턴스를 vector로 관리하며, 층을 오가도 몬스터·아이템 상태가 그대로 유지됩니다.
층간 이동은 Gate 오브젝트로 이루어지며, 몬스터를 모두 처치하면 다음 층이 열립니다.

스테이지를 전환할 때는 현재 층의 오브젝트(Gate, Monster, Drop)를 `splice`로 스테이지 자체 리스트에 옮겨 상태를 보존한 뒤, 새 스테이지의 `Initialize()`를 호출합니다.
보스를 처치하고 마을로 돌아오면 던전 전체를 `Safe_Delete`로 해제해, 다음에 진입할 때 새로 생성되도록 했습니다.

<details class="code-block">
<summary>StageMgr.cpp — Set_Stage <span class="file-badge">스테이지 전환 및 상태 보존</span></summary>

```cpp
void CStageMgr::Set_Stage(STAGEID eID) {
	m_eCurStage = eID;

	if (m_ePrevStage != m_eCurStage) {
		CSoundMgr::Get_Instance()->StopAll();

		if (!(CObjMgr::Get_Instance()->Get_GateList()->empty())) {m_pStage->Get_GateList()->splice((m_pStage->Get_GateList()->end()), (*CObjMgr::Get_Instance()->Get_GateList())); }
		if (!(CObjMgr::Get_Instance()->Get_MonsterList()->empty())) { m_pStage->Get_MonsterList()->splice((m_pStage->Get_MonsterList()->end()), (*CObjMgr::Get_Instance()->Get_MonsterList())); }
		if (!(CObjMgr::Get_Instance()->Get_DropList()->empty())) { m_pStage->Get_DropList()->splice((m_pStage->Get_DropList()->end()), (*CObjMgr::Get_Instance()->Get_DropList())); }
		if (!(CObjMgr::Get_Instance()->Get_NPCList()->empty())) { m_pStage->Get_NPCList()->splice((m_pStage->Get_NPCList()->end()), (*CObjMgr::Get_Instance()->Get_NPCList())); }
		CObjMgr::Get_Instance()->Delete_Object(OBJ_BULLET);
		CObjMgr::Get_Instance()->Delete_Object(OBJ_UI);
		CObjMgr::Get_Instance()->Delete_RenderList();
		CTileMgr::Get_Instance()->Release();

		if (m_ePrevStage == ST_TOWN || m_ePrevStage == ST_BOSS) { Safe_Delete(m_pStage); }
		if ((m_ePrevStage == ST_DF4 && m_eCurStage == ST_BOSS) || m_eCurStage == ST_TOWN) { std::for_each(m_vecDungeon.begin(), m_vecDungeon.end(), Safe_Delete<CStage*>); }
		if (m_ePrevStage == ST_TOWN || m_eCurStage == ST_TOWN) {
			CObjMgr::Get_Instance()->Reset_KillMonster();
			CObjMgr::Get_Instance()->Set_KillBelial(false);
			m_bClear = false;
		}

		switch (m_eCurStage) {
		case ST_TOWN:
			m_pStage = new CTown;
			break;

		case ST_DF0:
			if (!m_vecDungeon[0]) { m_vecDungeon[0] = new CDungeon_F0; }

			if (m_ePrevStage == ST_DF1) { m_vecDungeon[0]->Set_Back(true); }

			m_pStage = m_vecDungeon[0];
			break;

		case ST_DF1:
			if (!m_vecDungeon[1]) { m_vecDungeon[1] = new CDungeon_F1; }

			if (m_ePrevStage == ST_DF0) { m_vecDungeon[1]->Set_Back(false); }
			else { m_vecDungeon[1]->Set_Back(true); }

			m_pStage = m_vecDungeon[1];
			break;

		case ST_DF2:
			if (!m_vecDungeon[2]) { m_vecDungeon[2] = new CDungeon_F2; }

			if (m_ePrevStage == ST_DF1) { m_vecDungeon[2]->Set_Back(false); }
			else { m_vecDungeon[2]->Set_Back(true); }

			m_pStage = m_vecDungeon[2];
			break;

		case ST_DF3:
			if (!m_vecDungeon[3]) { m_vecDungeon[3] = new CDungeon_F3; }

			if (m_ePrevStage == ST_DF2) { m_vecDungeon[3]->Set_Back(false); }
			else { m_vecDungeon[3]->Set_Back(true); }

			m_pStage = m_vecDungeon[3];
			break;

		case ST_DF4:
			if (!m_vecDungeon[4]) { m_vecDungeon[4] = new CDungeon_F4; }

			if (m_ePrevStage == ST_DF3) { m_vecDungeon[4]->Set_Back(false); }
			else { m_vecDungeon[4]->Set_Back(true); }

			m_pStage = m_vecDungeon[4];
			break;

		case ST_BOSS:
			m_pStage = new CBoss;
			break;
		}
		m_pStage->Initialize();

		m_ePrevStage = m_eCurStage;
	}

	static_cast<CPlayer*>(CObjMgr::Get_Instance()->Get_Player())->Set_KeyLock(false);
	static_cast<CPlayer*>(CObjMgr::Get_Instance()->Get_Player())->Set_Visible(true);
}
```

</details>

### 타일 에디터

Edit 씬에서 타일을 배치·삭제할 수 있는 맵 에디터를 직접 만들었습니다.
배경 타일(BackTile)과 충돌 타일(FrontTile)을 나눠 관리하고, 스테이지별 맵 데이터는 파일로 저장·로드합니다.

### 아이템 및 경제

코인은 몬스터를 처치하면 포물선을 그리며 튀어나와 바닥에 떨어지고, 플레이어가 일정 반경(150px) 안에 들어오면 삼각함수 기반 호밍으로 자동 흡수됩니다.
인벤토리 슬롯으로 무기를 장착·교체할 수 있으며, 상점(Shop)·식당(Restaurant)·보물상자(TreasureChest)도 구현했습니다.

`DropItem()`은 아이템 상태에 따라 세 단계로 동작합니다.
스폰 직후(`m_bSpawn`)에는 포물선 공식으로 위로 튀어 오르는 연출을 재생하고, 이후에는 중력 낙하를 적용합니다.
플레이어의 픽업 범위 안에 들어온 코인(`m_bPickUp && ITEM_MONEY`)은 `Find_Target()`으로 플레이어 방향 각도를 구한 뒤 그 방향으로 호밍 이동합니다.

<details class="code-block">
<summary>Item.cpp — DropItem <span class="file-badge">아이템 드롭 &amp; 호밍 흡수</span></summary>

```cpp
void CItem::DropItem() {
	if (m_bSpawn) {
		float fJumpPower = m_fPower * m_fTime - GRAVITY * powf(m_fTime, 2) * 0.5f;
		if (fJumpPower < -16.f) { fJumpPower = -16.f; }

		m_tInfo.fY -= fJumpPower;
		m_fTime += 0.2f;
	}
	else if (!m_bSpawn && !m_bPickUp) {
		m_fFallSpeed += m_fSpeed;
		if (m_fFallSpeed > 16.f) { m_fFallSpeed = 16.f; }
		m_tInfo.fY += m_fFallSpeed;
	}
	else if (!m_bSpawn && m_bPickUp && m_eItemType == ITEM_MONEY) {
		Find_Target();

		m_tInfo.fX += m_fSpeed * cosf(m_fAngle * (PI / 180.f));
		m_tInfo.fY -= m_fSpeed * sinf(m_fAngle * (PI / 180.f));
	}
}

void CItem::Find_Target() {
POINT ptTarget{}, ptItem{};

	ptTarget.x = (long)CObjMgr::Get_Instance()->Get_Player()->Get_Info().fX;
	ptTarget.y = (long)CObjMgr::Get_Instance()->Get_Player()->Get_Info().fY;

	ptItem.x = (long)m_tInfo.fX;
	ptItem.y = (long)m_tInfo.fY;

	m_fAngle = CObjMgr::Get_Instance()->Find_Angle_AtoB(ptTarget, ptItem);
}
```

</details>

### NPC 상호작용

NPC 5종(Shopper, Giant, InnKeeper, Commander, Butler)을 구현했습니다.
RECT 교차 판정으로 상호작용 범위를 감지해, 플레이어가 가까이 오면 대화·거래 UI를 활성화합니다.

### 렌더링 최적화

GDI 더블 버퍼링으로 화면 깜빡임을 없애고, 타일 렌더링에는 뷰포트 기반 컬링을 적용해 화면 밖 타일은 그리지 않도록 했습니다.

## GDI 이미지 회전과 성능 대응

WinAPI의 GDI로 이미지를 회전하려면 보통 픽셀 단위 변환이 필요해 프레임 저하가 심합니다.
GDI+를 전면 도입하면 해결할 수 있지만, 약 1개월이라는 짧은 개발 기간 안에 기존 GDI 기반 렌더링 파이프라인을 모두 바꾸기는 어려웠습니다.

그래서 **GDI+ 대신** GDI의 `PlgBlt` 함수를 활용했습니다.
`PlgBlt`는 원본 사각형을 대상 평행사변형에 매핑하는 함수로, 회전 각도에 맞는 세 꼭짓점 좌표(`POINT[3]`)를 삼각함수로 직접 계산해 넘기면 GDI만으로 이미지를 회전할 수 있습니다.

이 방식을 무기 렌더링, 보스의 검 소환 연출처럼 **회전이 꼭 필요한 오브젝트에만 적용**해, GDI+ 없이도 프레임 저하를 막았습니다.
', '{"title":"Dungreed 모작 (WinAPI)","menu":"Dungreed 모작","subtitle":"C++과 WinAPI만으로 구현한 2D 로그라이크 액션 게임","thumbnail":"/media/thumbnails/dungreed.webp","role":"전체 (설계, 구현, 타일 에디터, 사운드)","youtube_id":"0cO1UhW1g5g","period":"2024.04 ~ 2024.05 (약 1개월)","members":"1인 개발","github":"https://github.com/Pyke-Lee/Jusin-Project/tree/main/3%EA%B0%9C%EC%9B%94/3%EA%B0%9C%EC%9B%94%EC%B0%A8%20API%20%EC%8B%9C%EC%97%B0%ED%9A%8C%20%EB%8D%98%EA%B7%B8%EB%A6%AC%EB%93%9C%20%EB%AA%A8%EC%9E%91","tech":["C++","WinAPI","FMOD"]}', '', 1, 140);
UPDATE pages SET html = '<h2 id="프로젝트-개요">프로젝트 개요</h2>
<p>자주 즐기던 로그라이크 액션 게임 Dungreed를 WinAPI로 모작한 개인 프로젝트입니다.
엔진이나 외부 그래픽 라이브러리 없이 <strong>C++과 WinAPI(GDI)만으로</strong> 게임의 핵심 시스템을 구현하는 것을 목표로 했습니다.</p>
<h2 id="아키텍처">아키텍처</h2>
<p>각 시스템을 독립된 싱글톤 매니저 클래스로 분리했습니다.</p>
<ul>
<li><strong>ObjMgr</strong> — 오브젝트 생성·소멸·렌더 순서 관리</li>
<li><strong>SceneMgr / StageMgr</strong> — 씬 전환(Logo → Menu → Game)과 스테이지 전환(Town → Dungeon F0~F4 → Boss) 분리</li>
<li><strong>CollisionMgr / LineMgr</strong> — RECT 기반 충돌과 라인 기반 지형 충돌을 별도로 처리</li>
<li><strong>TileMgr</strong> — 타일맵 로드·렌더·컬링, 자체 타일 에디터(Edit 씬) 지원</li>
<li><strong>BmpMgr</strong> — 비트맵 리소스 로드 및 더블 버퍼링 렌더</li>
<li><strong>SoundMgr</strong> — FMOD 기반 BGM·효과음 관리</li>
<li><strong>ScrollMgr</strong> — 카메라 스크롤 및 뷰포트 좌표 변환</li>
<li><strong>UIMgr / TextMgr</strong> — HUD, 데미지 텍스트 팝업</li>
</ul>
<p>오브젝트 생성에는 Abstract Factory 패턴을 사용하고, 게임 루프는 <code>GetTickCount64</code> 기반 10ms 고정 타임스텝으로 동작합니다.</p>
<p>모든 게임 오브젝트는 <code>CObj</code>를 상속받으며, <code>CAbstractFactory&lt;T&gt;::Create()</code>를 통해 타입별 인스턴스를 생성합니다.
팩토리를 템플릿으로 구현했기 때문에, 새 오브젝트 타입을 추가해도 팩토리 코드를 고칠 필요 없이 <code>CObj</code>만 상속하면 같은 생성 흐름(<code>new</code> → <code>Initialize()</code>)을 따릅니다.</p>
<details class="code-block">
<summary>AbstractFactory.h <span class="file-badge">템플릿 팩토리</span></summary><pre><code class="language-cpp">#pragma once
#include &quot;Obj.h&quot;

template&lt;typename T&gt;
class CAbstractFactory {
public:
CAbstractFactory() {}
~CAbstractFactory() {}

public:
static CObj* Create() {
CObj* pObj = new T;
pObj-&gt;Initialize();

		return pObj;
	}
};
</code></pre>
</details><h2 id="주요-구현-내용">주요 구현 내용</h2>
<h3 id="플레이어-시스템">플레이어 시스템</h3>
<p>이동, 점프, 대시(3회 충전 + 시간 기반 회복), 허기(Food) 시스템을 구현했습니다.
능력치는 분노(공격력)·인내(방어력)·신비·탐욕·집중 5종이며, 캐릭터의 좌우 반전과 무기 조준은 마우스 위치를 따라갑니다.</p>
<p>플레이어 클래스는 <code>CEntity</code>를 상속받아 HP·데미지 처리를 공유하면서, 대시 충전·능력치·인벤토리 등 플레이어 고유 시스템을 멤버로 관리합니다.
<code>Take_Damage</code>는 <code>final override</code>로 선언해 하위 클래스에서 다시 재정의하지 못하게 했고, 능력치는 기본 스탯에 강화 수치를 곱한 값을 더하는 방식으로 계산합니다.</p>
<details class="code-block">
<summary>Player.h <span class="file-badge">플레이어 클래스 구조</span></summary><pre><code class="language-cpp">#pragma once
#include &quot;Entity.h&quot;

#define DEFAULT_PLAYER_HP				100
#define DEFAULT_PLAYER_FOOD				100
#define DEFAULT_PLAYER_DASH_COUNT		3
#define DEFAULT_PLAYER_MOVE_SPEED		6.f
#define DEFAULT_PLAYER_PICKUP_RADIUS	150.f

#define DASH_REGEN_TIME					1500

#define ABILITY_WRATH					2
#define ABILITY_PATIENCE				1
#define ABILITY_MYSTIC					1
#define ABILITY_GREED					2
#define ABILITY_FOCUS					2
#define ABILITY_MAX						20

class CPlayer : public CEntity {
public:
enum STATE { IDLE, WALK, RUN, JUMP, DEAD, END };
enum ABILITY { WRATH, PATIENCE, MYSTIC, GREED, FOCUS, ABILITY_END };

public:
CPlayer() {}
virtual ~CPlayer() { Release(); }

public:
virtual void	Initialize()				override;
virtual int		Update()					override;
virtual void	Late_Update()				override;
virtual void	Render(HDC hDC)				override;
virtual void	Release()					override;
virtual bool	Take_Damage(int _iDmg)	final override;

public:
bool		Get_Down() { return m_bDown; }
bool		Get_Dash() { return m_bDash; }
bool		Get_GodMode() { return m_bGodMode; }
bool		Get_Visible() { return m_bVisible; }
int			Get_Money() { return m_iMoney; }
int			Get_MaxFood() { return m_iMaxFood; }
int			Get_CurFood() { return m_iCurFood; }
int			Get_MaxDash() { return m_iMaxDash; }
int			Get_CurDash() { return m_iDashCount; }
RECT&amp;		Get_HitRect() { return m_tHitRect; }

public:
bool		Get_StatusOpen() { return m_bStatus; }
int			Get_Pow() { return (m_iPow + (m_iWrath * ABILITY_WRATH)); }
int			Get_Defence() { return (m_iDefence + (m_iPatience * ABILITY_PATIENCE)); }
int			Get_Tough() { return m_iTough; }
int			Get_Critical() { return (m_iCritical + (m_iMystic * ABILITY_MYSTIC)); }
int			Get_CriticalDmg() { return (m_iCriticalDmg + (m_iFocus * ABILITY_FOCUS)); }
int			Get_Dodge() { return (m_iDodge + (m_iMystic * ABILITY_MYSTIC)); }
float		Get_AttackSpeed();

public:
int			Get_Level() { return m_iLevel; }
int			Get_Wrath() { return m_iWrath; }
int			Get_Patience() { return m_iPatience; }
int			Get_Mystic() { return m_iMystic; }
int			Get_Greed() { return m_iGreed; }
int			Get_Focus() { return m_iFocus; }
int			Get_AbilityPoint() { return m_iPoint; }

public:
void		Set_Ability(ABILITY eAbility, int iValue);
void		Reset_Ability();

public:
void		Set_StatusOpen() { m_bStatus = !m_bStatus; }
void		Set_Pow(int _iValue) { m_iPow += _iValue; }
void		Set_Defence(int _iValue) { m_iDefence += _iValue; }
void		Set_Tough(int _iValue) { m_iTough += _iValue; }
void		Set_Critical(int _iValue) { m_iCritical += _iValue; }
void		Set_CriticalDmg(int _iValue) { m_iCriticalDmg += _iValue; }
void		Set_Dodge(int _iValue) { m_iDodge += _iValue; }

public:
void		Set_Down() { m_bDown = false; }
void		Set_Money(int _iMoney) { m_iMoney += _iMoney; }
void		Set_MainHand(CObj* pItem) { Safe_Delete(m_pMainHand); m_pMainHand = pItem; }
void		Set_SubHand(CObj* pItem) { Safe_Delete(m_pSubHand); m_pSubHand = pItem; }
void		Set_Visible(bool bCheck) { m_bVisible = bCheck; }
void		Set_KeyLock(bool bCheck) { m_bKeyLock = bCheck; }
void		Set_HitRect(long lLeft, long lTop, long lRight, long lBottom) { m_tHitRect = { lLeft, lTop, lRight, lBottom }; }
void		Set_CurFood(int iFood);

public:
void		Land();
void		Calc_Damage();
void		Reset();

private:
void		Get_Key();
void		Jumping();
void		Dash();
void		Chasing_Mouse();
void		Motion_Change();
void		Fixed_Pos();
void		Find_Item_Radius();
void		Attack();
void		Update_HandPos();

private:
bool		m_bJump = false;
bool		m_bDown = false;
bool		m_bDash = false;
bool		m_bCharge = false;
bool		m_bDoubleJump = false;
bool		m_bAttack = false;
bool		m_bVisible = true;
bool		m_bKeyLock = false;
bool		m_bAttackCheck = false;

	float		m_fFindRadius = DEFAULT_PLAYER_PICKUP_RADIUS;
	float		m_fDashAngle = 0.f;

	int			m_iMaxDash = 3;
	int			m_iDashCount = 3;
	int			m_iMoney = 0;
	int			m_iMaxFood = 0;
	int			m_iCurFood = 0;
	int			m_iMaxDoubleJump = 1;
	int			m_iDoubleJump = 1;
	int			m_iSwing = 0;

	STATE		m_ePrevState = END;
	STATE		m_eCurState = IDLE;

	POINTF		m_ptRightHand = { 0, 0 };
	POINTF		m_ptLeftHand = { 0, 0 };

	DWORD		m_dwPrev = (DWORD)GetTickCount64();
	DWORD		m_dwDash = (DWORD)GetTickCount64();
	DWORD		m_dwTime = (DWORD)GetTickCount64();
	DWORD		m_dwDelay = (DWORD)GetTickCount64();
	DWORD		m_dwDown = (DWORD)GetTickCount64();
	DWORD		m_dwGod = 0;
	DWORD		m_dwSwing = 0;

	CObj*		m_pMainHand = nullptr;
	CObj*		m_pSubHand = nullptr;

	RECT		m_tHitRect { 0, 0, 0, 0 };

	BLENDFUNCTION m_tBf = { AC_SRC_OVER, 0, 255, AC_SRC_ALPHA };

	bool		m_bStatus = false;
	int			m_iPow = 0;
	int			m_iDefence = 0;
	int			m_iTough = 0;
	int			m_iCritical = 0;
	int			m_iCriticalDmg = 50;
	int			m_iDodge = 0;

	int			m_iLevel = 30;
	int			m_iWrath = 0;
	int			m_iPatience = 0;
	int			m_iMystic = 0;
	int			m_iGreed = 0;
	int			m_iFocus = 0;
	int			m_iPoint = 0;
};
</code></pre>
</details><h3 id="전투-및-무기">전투 및 무기</h3>
<p>무기는 한손검(Gladius), 양손검(GreatSword), 방패(RoundShield), 총기(Colt) 4종입니다.
타입마다 공격 패턴과 딜레이가 다르고, <code>PlgBlt</code> 기반 회전 렌더링으로 무기가 마우스 방향을 향해 회전합니다.
투사체는 무기·몬스터마다 별도의 Bullet 클래스로 구현했습니다.</p>
<p>모든 무기는 <code>CWeapon</code>을 상속받으며, <code>TYPE</code> 열거형으로 한손(ONE)·양손(TWO)·총기(GUN)를 구분합니다.
<code>Rotate()</code>에서 <code>PlgBlt</code>에 필요한 세 꼭짓점 좌표(<code>POINT[3]</code>)를 삼각함수로 계산하고, 각 무기의 <code>Render</code>에서 이 좌표로 회전된 이미지를 출력합니다.</p>
<details class="code-block">
<summary>Weapon.h <span class="file-badge">무기 기반 클래스</span></summary><pre><code class="language-cpp">#pragma once
#include &quot;Item.h&quot;

class CWeapon : public CItem {
public:
enum TYPE { ONE, TWO, GUN, END };

public:
CWeapon() {}
virtual ~CWeapon() {};

public:
virtual void	Initialize()		PURE;
virtual int		Update()			PURE;
virtual void	Late_Update()		PURE;
virtual void	Render(HDC hDC)		PURE;
virtual void	Release()			PURE;
virtual void	PickUp()			PURE;

public:
void			Rotate();

	bool			Get_Equip() { return m_bEquip; }
	void			Set_Equip(bool bCheck) { m_bEquip = bCheck; }
	DWORD			Get_DelayTime() { return m_dwDelayTime; }
	TYPE			Get_WeaponType() { return m_eWeaponType; }
	int				Get_Price() { return m_iPrice; }
	TCHAR*			Get_Name() { return m_pName; }
	void			Set_Price(int iPrice) { m_iPrice = iPrice; }
	bool			Get_Sell() { return m_bSell; }
	void			Set_Sell(bool bCheck) { m_bSell = bCheck; }

protected:
POINT			m_tPoint[3] { {0,0}, {0,0}, {0,0} };
bool			m_bEquip = false;
TYPE			m_eWeaponType = END;
int				m_iPrice = 0;
DWORD			m_dwDelayTime = 0;
bool			m_bSell = true;
bool			m_bInv = false;
TCHAR			m_pName[256] = L&quot;&quot;;
};
</code></pre>
</details><h3 id="몬스터-및-보스">몬스터 및 보스</h3>
<p>일반 몬스터 4종(Banshee, RedGiantBat, Minotaur, GiantSkeleton)은 각자 원거리 또는 근거리 공격 패턴을 가지며, 자체 중력·낙하 처리와 타일 충돌 기반 착지 판정이 적용됩니다.</p>
<p>보스 Belial은 손(Hand)을 분리한 다관절 구조에 검 소환(Belial_Sword), 4방향 나선 탄막(Belial_Bullet) 등 여러 패턴을 조합해 구현했습니다.</p>
<p>소환된 검은 플레이어 쪽으로 각도를 맞추다가, <code>Set_Fire()</code>가 호출되면 그 각도로 곧게 날아갑니다.
<code>Rotate()</code>에서 대각선 길이와 삼각함수로 <code>POINT[3]</code>를 계산하는 방식은 무기 회전과 같지만, 여기서는 플레이어 좌표를 실시간으로 추적해 각도를 갱신합니다.</p>
<details class="code-block">
<summary>Belial_Sword.cpp — Rotate <span class="file-badge">보스 검 회전 좌표 계산</span></summary><pre><code class="language-cpp">void CBelial_Sword::Rotate() {
	if (!m_bFire) {
		POINT ptBullet { (LONG)m_tInfo.fX, (LONG)m_tInfo.fY };
		POINT ptPlayer { (LONG)CObjMgr::Get_Instance()-&gt;Get_Player()-&gt;Get_Collider_Info().fX, (LONG)CObjMgr::Get_Instance()-&gt;Get_Player()-&gt;Get_Collider_Info().fY };
		m_fAngle = CObjMgr::Get_Instance()-&gt;Find_Angle_AtoB(ptPlayer, ptBullet);

		float _fAngle = -m_fAngle - 90.f;

		float fDiagonal = sqrtf(powf((m_tInfo.fCX * 0.5f), 2) + powf((m_tInfo.fCY * 0.5f), 2));

		m_tPoint[0].x = LONG((m_tInfo.fCX * 0.5f) + (fDiagonal * cosf((_fAngle + 225.f) * (PI / 180.f))));
		m_tPoint[0].y = LONG((m_tInfo.fCY * 0.5f) + (fDiagonal * sinf((_fAngle + 225.f) * (PI / 180.f))));

		m_tPoint[1].x = LONG((m_tInfo.fCX * 0.5f) + (fDiagonal * cosf((_fAngle + 315.f) * (PI / 180.f))));
		m_tPoint[1].y = LONG((m_tInfo.fCY * 0.5f) + (fDiagonal * sinf((_fAngle + 315.f) * (PI / 180.f))));

		m_tPoint[2].x = LONG((m_tInfo.fCX * 0.5f) + (fDiagonal * cosf((_fAngle + 135.f) * (PI / 180.f))));
		m_tPoint[2].y = LONG((m_tInfo.fCY * 0.5f) + (fDiagonal * sinf((_fAngle + 135.f) * (PI / 180.f))));
	}
}
</code></pre>
</details><p>탄막은 호출될 때마다 발사 각도를 5도씩 돌리며, 90도 간격으로 4발을 동시에 생성합니다.
<code>m_bRight</code> 플래그로 회전 방향을 바꿔 시계/반시계 방향 나선을 만들고, <code>CAbstractFactory&lt;CBelial_Bullet&gt;::Create()</code>로 탄막을 생성한 뒤 ObjMgr에 등록합니다.</p>
<details class="code-block">
<summary>Boss_Belial.cpp — Create_Bullet <span class="file-badge">4방향 나선 탄막</span></summary><pre><code class="language-cpp">void CBoss_Belial::Create_Bullet() {
	CSoundMgr::Get_Instance()-&gt;PlaySoundW(L&quot;SFX_Belial_Bullet.wav&quot;, SOUND_EFFECT, 1.f);

	if (m_bRight) { m_fAngle += 5.f; }
	else { m_fAngle -= 5.f; }

	CObj* pBullet = CAbstractFactory&lt;CBelial_Bullet&gt;::Create();
	pBullet-&gt;Set_Pos(m_tInfo.fX, (m_tInfo.fY + 110));
	pBullet-&gt;Set_Angle(m_fAngle);
	CObjMgr::Get_Instance()-&gt;Add_Object(OBJ_BULLET, pBullet);

	pBullet = CAbstractFactory&lt;CBelial_Bullet&gt;::Create();
	pBullet-&gt;Set_Pos(m_tInfo.fX, (m_tInfo.fY + 110));
	pBullet-&gt;Set_Angle((m_fAngle + 90.f));
	CObjMgr::Get_Instance()-&gt;Add_Object(OBJ_BULLET, pBullet);

	pBullet = CAbstractFactory&lt;CBelial_Bullet&gt;::Create();
	pBullet-&gt;Set_Pos(m_tInfo.fX, (m_tInfo.fY + 110));
	pBullet-&gt;Set_Angle((m_fAngle + 180.f));
	CObjMgr::Get_Instance()-&gt;Add_Object(OBJ_BULLET, pBullet);

	pBullet = CAbstractFactory&lt;CBelial_Bullet&gt;::Create();
	pBullet-&gt;Set_Pos(m_tInfo.fX, (m_tInfo.fY + 110));
	pBullet-&gt;Set_Angle((m_fAngle + 270.f));
	CObjMgr::Get_Instance()-&gt;Add_Object(OBJ_BULLET, pBullet);
}
</code></pre>
</details><h3 id="던전-및-스테이지">던전 및 스테이지</h3>
<p>스테이지는 Town → Dungeon 5개 층(F0~F4) → Boss 순서로 진행됩니다.
StageMgr가 각 층의 인스턴스를 vector로 관리하며, 층을 오가도 몬스터·아이템 상태가 그대로 유지됩니다.
층간 이동은 Gate 오브젝트로 이루어지며, 몬스터를 모두 처치하면 다음 층이 열립니다.</p>
<p>스테이지를 전환할 때는 현재 층의 오브젝트(Gate, Monster, Drop)를 <code>splice</code>로 스테이지 자체 리스트에 옮겨 상태를 보존한 뒤, 새 스테이지의 <code>Initialize()</code>를 호출합니다.
보스를 처치하고 마을로 돌아오면 던전 전체를 <code>Safe_Delete</code>로 해제해, 다음에 진입할 때 새로 생성되도록 했습니다.</p>
<details class="code-block">
<summary>StageMgr.cpp — Set_Stage <span class="file-badge">스테이지 전환 및 상태 보존</span></summary><pre><code class="language-cpp">void CStageMgr::Set_Stage(STAGEID eID) {
	m_eCurStage = eID;

	if (m_ePrevStage != m_eCurStage) {
		CSoundMgr::Get_Instance()-&gt;StopAll();

		if (!(CObjMgr::Get_Instance()-&gt;Get_GateList()-&gt;empty())) {m_pStage-&gt;Get_GateList()-&gt;splice((m_pStage-&gt;Get_GateList()-&gt;end()), (*CObjMgr::Get_Instance()-&gt;Get_GateList())); }
		if (!(CObjMgr::Get_Instance()-&gt;Get_MonsterList()-&gt;empty())) { m_pStage-&gt;Get_MonsterList()-&gt;splice((m_pStage-&gt;Get_MonsterList()-&gt;end()), (*CObjMgr::Get_Instance()-&gt;Get_MonsterList())); }
		if (!(CObjMgr::Get_Instance()-&gt;Get_DropList()-&gt;empty())) { m_pStage-&gt;Get_DropList()-&gt;splice((m_pStage-&gt;Get_DropList()-&gt;end()), (*CObjMgr::Get_Instance()-&gt;Get_DropList())); }
		if (!(CObjMgr::Get_Instance()-&gt;Get_NPCList()-&gt;empty())) { m_pStage-&gt;Get_NPCList()-&gt;splice((m_pStage-&gt;Get_NPCList()-&gt;end()), (*CObjMgr::Get_Instance()-&gt;Get_NPCList())); }
		CObjMgr::Get_Instance()-&gt;Delete_Object(OBJ_BULLET);
		CObjMgr::Get_Instance()-&gt;Delete_Object(OBJ_UI);
		CObjMgr::Get_Instance()-&gt;Delete_RenderList();
		CTileMgr::Get_Instance()-&gt;Release();

		if (m_ePrevStage == ST_TOWN || m_ePrevStage == ST_BOSS) { Safe_Delete(m_pStage); }
		if ((m_ePrevStage == ST_DF4 &amp;&amp; m_eCurStage == ST_BOSS) || m_eCurStage == ST_TOWN) { std::for_each(m_vecDungeon.begin(), m_vecDungeon.end(), Safe_Delete&lt;CStage*&gt;); }
		if (m_ePrevStage == ST_TOWN || m_eCurStage == ST_TOWN) {
			CObjMgr::Get_Instance()-&gt;Reset_KillMonster();
			CObjMgr::Get_Instance()-&gt;Set_KillBelial(false);
			m_bClear = false;
		}

		switch (m_eCurStage) {
		case ST_TOWN:
			m_pStage = new CTown;
			break;

		case ST_DF0:
			if (!m_vecDungeon[0]) { m_vecDungeon[0] = new CDungeon_F0; }

			if (m_ePrevStage == ST_DF1) { m_vecDungeon[0]-&gt;Set_Back(true); }

			m_pStage = m_vecDungeon[0];
			break;

		case ST_DF1:
			if (!m_vecDungeon[1]) { m_vecDungeon[1] = new CDungeon_F1; }

			if (m_ePrevStage == ST_DF0) { m_vecDungeon[1]-&gt;Set_Back(false); }
			else { m_vecDungeon[1]-&gt;Set_Back(true); }

			m_pStage = m_vecDungeon[1];
			break;

		case ST_DF2:
			if (!m_vecDungeon[2]) { m_vecDungeon[2] = new CDungeon_F2; }

			if (m_ePrevStage == ST_DF1) { m_vecDungeon[2]-&gt;Set_Back(false); }
			else { m_vecDungeon[2]-&gt;Set_Back(true); }

			m_pStage = m_vecDungeon[2];
			break;

		case ST_DF3:
			if (!m_vecDungeon[3]) { m_vecDungeon[3] = new CDungeon_F3; }

			if (m_ePrevStage == ST_DF2) { m_vecDungeon[3]-&gt;Set_Back(false); }
			else { m_vecDungeon[3]-&gt;Set_Back(true); }

			m_pStage = m_vecDungeon[3];
			break;

		case ST_DF4:
			if (!m_vecDungeon[4]) { m_vecDungeon[4] = new CDungeon_F4; }

			if (m_ePrevStage == ST_DF3) { m_vecDungeon[4]-&gt;Set_Back(false); }
			else { m_vecDungeon[4]-&gt;Set_Back(true); }

			m_pStage = m_vecDungeon[4];
			break;

		case ST_BOSS:
			m_pStage = new CBoss;
			break;
		}
		m_pStage-&gt;Initialize();

		m_ePrevStage = m_eCurStage;
	}

	static_cast&lt;CPlayer*&gt;(CObjMgr::Get_Instance()-&gt;Get_Player())-&gt;Set_KeyLock(false);
	static_cast&lt;CPlayer*&gt;(CObjMgr::Get_Instance()-&gt;Get_Player())-&gt;Set_Visible(true);
}
</code></pre>
</details><h3 id="타일-에디터">타일 에디터</h3>
<p>Edit 씬에서 타일을 배치·삭제할 수 있는 맵 에디터를 직접 만들었습니다.
배경 타일(BackTile)과 충돌 타일(FrontTile)을 나눠 관리하고, 스테이지별 맵 데이터는 파일로 저장·로드합니다.</p>
<h3 id="아이템-및-경제">아이템 및 경제</h3>
<p>코인은 몬스터를 처치하면 포물선을 그리며 튀어나와 바닥에 떨어지고, 플레이어가 일정 반경(150px) 안에 들어오면 삼각함수 기반 호밍으로 자동 흡수됩니다.
인벤토리 슬롯으로 무기를 장착·교체할 수 있으며, 상점(Shop)·식당(Restaurant)·보물상자(TreasureChest)도 구현했습니다.</p>
<p><code>DropItem()</code>은 아이템 상태에 따라 세 단계로 동작합니다.
스폰 직후(<code>m_bSpawn</code>)에는 포물선 공식으로 위로 튀어 오르는 연출을 재생하고, 이후에는 중력 낙하를 적용합니다.
플레이어의 픽업 범위 안에 들어온 코인(<code>m_bPickUp &amp;&amp; ITEM_MONEY</code>)은 <code>Find_Target()</code>으로 플레이어 방향 각도를 구한 뒤 그 방향으로 호밍 이동합니다.</p>
<details class="code-block">
<summary>Item.cpp — DropItem <span class="file-badge">아이템 드롭 &amp; 호밍 흡수</span></summary><pre><code class="language-cpp">void CItem::DropItem() {
	if (m_bSpawn) {
		float fJumpPower = m_fPower * m_fTime - GRAVITY * powf(m_fTime, 2) * 0.5f;
		if (fJumpPower &lt; -16.f) { fJumpPower = -16.f; }

		m_tInfo.fY -= fJumpPower;
		m_fTime += 0.2f;
	}
	else if (!m_bSpawn &amp;&amp; !m_bPickUp) {
		m_fFallSpeed += m_fSpeed;
		if (m_fFallSpeed &gt; 16.f) { m_fFallSpeed = 16.f; }
		m_tInfo.fY += m_fFallSpeed;
	}
	else if (!m_bSpawn &amp;&amp; m_bPickUp &amp;&amp; m_eItemType == ITEM_MONEY) {
		Find_Target();

		m_tInfo.fX += m_fSpeed * cosf(m_fAngle * (PI / 180.f));
		m_tInfo.fY -= m_fSpeed * sinf(m_fAngle * (PI / 180.f));
	}
}

void CItem::Find_Target() {
POINT ptTarget{}, ptItem{};

	ptTarget.x = (long)CObjMgr::Get_Instance()-&gt;Get_Player()-&gt;Get_Info().fX;
	ptTarget.y = (long)CObjMgr::Get_Instance()-&gt;Get_Player()-&gt;Get_Info().fY;

	ptItem.x = (long)m_tInfo.fX;
	ptItem.y = (long)m_tInfo.fY;

	m_fAngle = CObjMgr::Get_Instance()-&gt;Find_Angle_AtoB(ptTarget, ptItem);
}
</code></pre>
</details><h3 id="npc-상호작용">NPC 상호작용</h3>
<p>NPC 5종(Shopper, Giant, InnKeeper, Commander, Butler)을 구현했습니다.
RECT 교차 판정으로 상호작용 범위를 감지해, 플레이어가 가까이 오면 대화·거래 UI를 활성화합니다.</p>
<h3 id="렌더링-최적화">렌더링 최적화</h3>
<p>GDI 더블 버퍼링으로 화면 깜빡임을 없애고, 타일 렌더링에는 뷰포트 기반 컬링을 적용해 화면 밖 타일은 그리지 않도록 했습니다.</p>
<h2 id="gdi-이미지-회전과-성능-대응">GDI 이미지 회전과 성능 대응</h2>
<p>WinAPI의 GDI로 이미지를 회전하려면 보통 픽셀 단위 변환이 필요해 프레임 저하가 심합니다.
GDI+를 전면 도입하면 해결할 수 있지만, 약 1개월이라는 짧은 개발 기간 안에 기존 GDI 기반 렌더링 파이프라인을 모두 바꾸기는 어려웠습니다.</p>
<p>그래서 <strong>GDI+ 대신</strong> GDI의 <code>PlgBlt</code> 함수를 활용했습니다.
<code>PlgBlt</code>는 원본 사각형을 대상 평행사변형에 매핑하는 함수로, 회전 각도에 맞는 세 꼭짓점 좌표(<code>POINT[3]</code>)를 삼각함수로 직접 계산해 넘기면 GDI만으로 이미지를 회전할 수 있습니다.</p>
<p>이 방식을 무기 렌더링, 보스의 검 소환 연출처럼 <strong>회전이 꼭 필요한 오브젝트에만 적용</strong>해, GDI+ 없이도 프레임 저하를 막았습니다.</p>
' WHERE path = '/winapi/personal/dungreed/' AND html = '' AND version = 1;
